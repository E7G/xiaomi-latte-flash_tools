// SPDX-License-Identifier: GPL-2.0-only
/*
 * Bring up the Mi Pad 2 FTSC1000 on stock Linux when firmware hides it.
 * Resource values follow linux_latte 785e54aea (x86-android-tablets).
 * This is a one-shot board description, not a replacement HID driver.
 */
#include <linux/acpi.h>
#include <linux/dmi.h>
#include <linux/gpio/consumer.h>
#include <linux/gpio/machine.h>
#include <linux/i2c.h>
#include <linux/irq.h>
#include <linux/module.h>
#include <linux/platform_device.h>
#include <linux/property.h>

#if !IS_ENABLED(CONFIG_I2C_HID_OF) || !IS_ENABLED(CONFIG_HID_MULTITOUCH) || \
	!IS_ENABLED(CONFIG_GPIOLIB) || !IS_ENABLED(CONFIG_ACPI) || !IS_ENABLED(CONFIG_DMI)
#error "Need ACPI, DMI, GPIOLIB, I2C_HID_OF and HID_MULTITOUCH"
#endif

#ifndef CONFIG_MODULE_UNLOAD
#error "Require CONFIG_MODULE_UNLOAD for rollback"
#endif

#define LATTE_ADDR 0x38
#define LATTE_NAME "latte-ftsc1000"

static const struct property_entry latte_props[] = {
	PROPERTY_ENTRY_U32("hid-descr-addr", 0),
	PROPERTY_ENTRY_U32("post-reset-deassert-delay-ms", 120),
	{ }
};

static const struct software_node latte_node = {
	.properties = latte_props,
};

GPIO_LOOKUP_SINGLE(latte_irq, LATTE_NAME, "INT33FF:03", 77, "irq", GPIO_ACTIVE_HIGH);
GPIO_LOOKUP_SINGLE(latte_reset, "i2c-FTSC1000", "INT33FF:01", 20, "reset", GPIO_ACTIVE_LOW);

static int latte_match(struct device *dev, const void *data)
{
	struct i2c_client *client = i2c_verify_client(dev);

	/* The alternate Atmel panels use the same reset and interrupt. */
	return client && (client->addr == LATTE_ADDR || client->addr == 0x4a ||
			  client->addr == 0x4b);
}

static void latte_drop_reset(void *data)
{
	gpiod_remove_lookup_table(data);
}

static void latte_drop_client(void *data)
{
	i2c_unregister_device(data);
}

static int latte_add(struct device *dev, struct i2c_adapter *adap)
{
	struct i2c_board_info info = {
		I2C_BOARD_INFO("hid-over-i2c", LATTE_ADDR),
		.dev_name = "FTSC1000",
		.swnode = &latte_node,
	};
	struct i2c_client *client;
	struct gpio_desc *gpio;
	struct device *owner;
	int ret;

	/* Do not acquire or reconfigure either GPIO on an occupied bus. */
	owner = device_find_child(&adap->dev, NULL, latte_match);
	if (owner) {
		put_device(owner);
		return -EBUSY;
	}

	gpiod_add_lookup_table(&latte_irq);
	gpio = devm_gpiod_get(dev, "irq", GPIOD_ASIS);
	gpiod_remove_lookup_table(&latte_irq);
	if (IS_ERR(gpio))
		return PTR_ERR(gpio);

	info.irq = gpiod_to_irq(gpio);
	if (info.irq <= 0)
		return info.irq ?: -EINVAL;

	/* i2c-hid requests IRQF_TRIGGER_LOW for an unconfigured IRQ. */
	switch (irq_get_trigger_type(info.irq)) {
	case IRQ_TYPE_NONE:
	case IRQ_TYPE_LEVEL_LOW:
		break;
	default:
		return -EBUSY;
	}

	/* Keep this lookup alive for asynchronous probe and driver rebind. */
	gpiod_add_lookup_table(&latte_reset);
	ret = devm_add_action_or_reset(dev, latte_drop_reset, &latte_reset);
	if (ret)
		return ret;

	client = i2c_new_client_device(adap, &info);
	if (IS_ERR(client))
		return PTR_ERR(client);

	return devm_add_action_or_reset(dev, latte_drop_client, client);
}

/* Match the disabled firmware description, not just an empty bus. */
static int latte_hidden(struct acpi_device *child, void *data)
{
	const char *hid = acpi_device_hid(child);
	unsigned int *count = data;
	unsigned long long sta;

	/* TCSE, TCS0 and TCSC share GPO3:77 and GPO1:20 with TCSD.
	 * Check _STA even when the alternate client has not probed yet.
	 */
	if (!strcmp(hid, "ATML1000") || !strcmp(hid, "FTSC0001")) {
		if (ACPI_FAILURE(acpi_bus_get_status_handle(child->handle, &sta)) || sta)
			return -ENODEV;
		return 0;
	}
	if (strcmp(hid, "FTSC1000"))
		return 0;
	if (ACPI_FAILURE(acpi_bus_get_status_handle(child->handle, &sta)) || sta)
		return -ENODEV;
	(*count)++;
	return 0;
}

static int __init latte_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct acpi_device *adev;
	struct i2c_adapter *adap;
	struct device *controller;
	unsigned int hidden = 0;
	acpi_handle handle;
	int ret = -ENODEV;

	if (ACPI_FAILURE(acpi_get_handle(NULL, "\\_SB_.PCI0.I2C6", &handle)))
		return -ENODEV;

	adev = acpi_get_acpi_dev(handle);
	if (!adev)
		return -ENODEV;

	if (acpi_dev_for_each_child(adev, latte_hidden, &hidden) || hidden != 1) {
		acpi_dev_put(adev);
		return -ENODEV;
	}

	controller = bus_find_device_by_acpi_dev(&platform_bus_type, adev);
	acpi_dev_put(adev);
	if (!controller)
		return -ENODEV;

	/* Link to the controller before taking any adapter reference. Its
	 * driver's removal must unbind us before i2c_del_adapter().
	 */
	if (!device_trylock(controller)) {
		ret = -EBUSY;
		goto put;
	}
	if (!device_is_bound(controller))
		goto unlock;
	if (!device_link_add(dev, controller, DL_FLAG_AUTOREMOVE_CONSUMER)) {
		ret = -EINVAL;
		goto unlock;
	}

	adap = i2c_acpi_find_adapter_by_handle(handle);
	if (adap) {
		if (adap->dev.parent == controller)
			ret = latte_add(dev, adap);
		put_device(&adap->dev);
	}
unlock:
	device_unlock(controller);
put:
	put_device(controller);
	if (ret)
		return dev_err_probe(dev, ret, "FTSC1000 fallback not registered\n");

	dev_info(dev, "registered FTSC1000 on I2C6; verify input separately\n");
	return 0;
}

static struct platform_driver latte_driver = {
	.driver.name = LATTE_NAME,
};

static struct platform_device *latte_device;

static int __init latte_init(void)
{
	if (!dmi_match(DMI_SYS_VENDOR, "Xiaomi Inc") ||
	    !dmi_match(DMI_PRODUCT_NAME, "Mipad2") ||
	    !acpi_dev_found("FTSC1000") || acpi_dev_present("FTSC1000", NULL, -1))
		return -ENODEV;

	latte_device = platform_create_bundle(&latte_driver, latte_probe, NULL, 0, NULL, 0);
	return PTR_ERR_OR_ZERO(latte_device);
}
module_init(latte_init);

static void __exit latte_exit(void)
{
	platform_device_unregister(latte_device);
	platform_driver_unregister(&latte_driver);
}
module_exit(latte_exit);

MODULE_DESCRIPTION("Mi Pad 2 hidden FTSC1000 I2C-HID fallback");
MODULE_LICENSE("GPL");
