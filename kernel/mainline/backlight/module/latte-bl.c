// SPDX-License-Identifier: GPL-2.0-only
/* Temporary register-brightness control for the enumerated Mi Pad 2 BL02.
 * Never instantiate a client, force _STA, or change the controller mode.
 */
#include <linux/acpi.h>
#include <linux/backlight.h>
#include <linux/dmi.h>
#include <linux/i2c.h>
#include <linux/module.h>
#include <asm/cpu_device_id.h>
#include <asm/intel-family.h>

#if !IS_ENABLED(CONFIG_ACPI) || !IS_ENABLED(CONFIG_DMI) || !IS_ENABLED(CONFIG_MODULE_UNLOAD)
#error "Require ACPI, DMI and unload support"
#endif

#define BRIGHTNESS 0x00
#define CONTROL 0x01

struct latte_bl {
	struct i2c_client *client;
	struct backlight_device *bd;
	int initial;
	int last;
};

/* Caller holds the adapter segment. Do not interleave the mode and
 * brightness checks with an i915 VBT transfer on the same adapter.
 */
static int latte_sample_locked(struct i2c_client *client)
{
	union i2c_smbus_data data;
	int ret;

	ret = __i2c_smbus_xfer(client->adapter, client->addr, client->flags,
			       I2C_SMBUS_READ, CONTROL, I2C_SMBUS_BYTE_DATA, &data);
	if (ret < 0)
		return ret;
	/* The panel VBT writes 0x82, then 0x83. Never change those bits. */
	if (data.byte != 0x83)
		return -ENODEV;
	ret = __i2c_smbus_xfer(client->adapter, client->addr, client->flags,
			       I2C_SMBUS_READ, BRIGHTNESS, I2C_SMBUS_BYTE_DATA, &data);
	return ret < 0 ? ret : data.byte;
}

static int latte_change(struct latte_bl *bl, u8 value)
{
	struct i2c_client *client = bl->client;
	union i2c_smbus_data data = { .byte = value };
	int ret;

	i2c_lock_bus(client->adapter, I2C_LOCK_SEGMENT);
	ret = latte_sample_locked(client);
	if (ret >= 0) {
		if (ret != bl->last)
			ret = -EBUSY;
		else if (value == bl->last)
			ret = 0;
		else
			ret = __i2c_smbus_xfer(client->adapter, client->addr, client->flags,
					       I2C_SMBUS_WRITE, BRIGHTNESS,
					       I2C_SMBUS_BYTE_DATA, &data);
	}
	i2c_unlock_bus(client->adapter, I2C_LOCK_SEGMENT);
	return ret;
}

static int latte_read(struct backlight_device *bd)
{
	struct latte_bl *bl = bl_get_data(bd);

	return i2c_smbus_read_byte_data(bl->client, BRIGHTNESS);
}

static int latte_update(struct backlight_device *bd)
{
	struct latte_bl *bl = bl_get_data(bd);
	int value = backlight_get_brightness(bd);
	int ret;

	/* This trial never blacks out the screen or drives panel power. */
	ret = value ? latte_change(bl, value) : -EINVAL;
	if (ret)
		/* The core sets props.brightness before invoking the driver. */
		bd->props.brightness = bl->last;
	else
		bl->last = value;
	return ret;
}

static const struct backlight_ops latte_ops = {
	.update_status = latte_update,
	.get_brightness = latte_read,
};

static bool latte_target(struct i2c_client *client)
{
	struct acpi_device *adev = ACPI_COMPANION(&client->dev);
	acpi_handle bus, panel, other;
	unsigned long long sta;

	if (!adev || !acpi_dev_hid_uid_match(adev, "LP855600", 2) ||
	    client->addr != 0x2c || client->flags & I2C_CLIENT_TEN ||
	    ACPI_FAILURE(acpi_get_handle(NULL, "\\_SB.PCI0.I2C2", &bus)) ||
	    bus != ACPI_HANDLE(&client->adapter->dev) ||
	    ACPI_FAILURE(acpi_get_handle(bus, "BL02", &panel)) || panel != adev->handle ||
	    ACPI_FAILURE(acpi_bus_get_status_handle(panel, &sta)) || sta != 15)
		return false;

	/* The Android sibling describes the same bus address. */
	return ACPI_SUCCESS(acpi_get_handle(bus, "BL01", &other)) &&
	       ACPI_SUCCESS(acpi_bus_get_status_handle(other, &sta)) && !sta;
}

static int latte_probe(struct i2c_client *client)
{
	struct backlight_properties props = {
		.type = BACKLIGHT_PLATFORM,
		.max_brightness = 255,
	};
	struct latte_bl *bl;
	int ret;

	if (!latte_target(client) ||
	    !i2c_check_functionality(client->adapter, I2C_FUNC_SMBUS_BYTE_DATA) ||
	    backlight_device_get_by_type(BACKLIGHT_PLATFORM) ||
	    backlight_device_get_by_type(BACKLIGHT_FIRMWARE) ||
	    backlight_device_get_by_type(BACKLIGHT_RAW))
		return -ENODEV;

	i2c_lock_bus(client->adapter, I2C_LOCK_SEGMENT);
	ret = latte_sample_locked(client);
	i2c_unlock_bus(client->adapter, I2C_LOCK_SEGMENT);
	if (ret <= 0)
		return ret ?: -ENODEV;

	bl = devm_kzalloc(&client->dev, sizeof(*bl), GFP_KERNEL);
	if (!bl)
		return -ENOMEM;
	bl->client = client;
	bl->initial = ret;
	bl->last = ret;
	props.brightness = ret;
	i2c_set_clientdata(client, bl);
	bl->bd = backlight_device_register("latte-bl02", &client->dev, bl,
					   &latte_ops, &props);
	return PTR_ERR_OR_ZERO(bl->bd);
}

static void latte_remove(struct i2c_client *client)
{
	struct latte_bl *bl = i2c_get_clientdata(client);

	backlight_device_unregister(bl->bd);
	/* Do not overwrite a later firmware or panel-sequencer change. */
	if (bl->last != bl->initial && latte_change(bl, bl->initial))
		dev_info(&client->dev, "panel changed or unavailable; brightness not restored\n");
}

/* No MODULE_DEVICE_TABLE: manual one-boot trial, not an autoload alias. */
static const struct acpi_device_id latte_ids[] = {
	{ "LP855600" },
	{}
};

static struct i2c_driver latte_driver = {
	.driver = {
		.name = "latte-bl",
		.acpi_match_table = latte_ids,
	},
	.probe = latte_probe,
	.remove = latte_remove,
};

static int __init latte_init(void)
{
	static const struct x86_cpu_id cpus[] = {
		X86_MATCH_VFM(INTEL_ATOM_AIRMONT, NULL),
		{}
	};

	if (!x86_match_cpu(cpus) || !dmi_match(DMI_SYS_VENDOR, "Xiaomi Inc") ||
	    !dmi_match(DMI_PRODUCT_NAME, "Mipad2"))
		return -ENODEV;
	return i2c_add_driver(&latte_driver);
}
module_init(latte_init);

static void __exit latte_exit(void)
{
	i2c_del_driver(&latte_driver);
}
module_exit(latte_exit);

MODULE_DESCRIPTION("Mi Pad 2 BL02 temporary brightness control");
MODULE_LICENSE("GPL");
