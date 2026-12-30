// SPDX-License-Identifier: GPL-2.0-only
/* Test only: fake firmware controller, two GPIO banks and HID-over-I2C target.
 * Use in the dedicated ACPI QEMU guest only. No host devices or registers.
 */
#include <linux/acpi.h>
#include <linux/dmi.h>
#include <linux/gpio/driver.h>
#include <linux/i2c.h>
#include <linux/interrupt.h>
#include <linux/irq.h>
#include <linux/module.h>
#include <linux/platform_device.h>
#include <linux/unaligned.h>

static int irq, reset_state = -1;
static unsigned int requests, transfers;
static unsigned long reset_released;
static bool occupied, conflict, noreset;
static unsigned int alternate_addr;
module_param(alternate_addr, uint, 0400);
module_param(noreset, bool, 0400);
module_param(conflict, bool, 0400);
module_param(occupied, bool, 0400);
module_param(requests, uint, 0444);
module_param(transfers, uint, 0444);

static const u8 report[] = {
	/* Touchscreen application, finger with tip, contact ID, X/Y, count. */
	0x05, 0x0d, 0x09, 4, 0xa1, 1, 0x85, 1, 0x09, 0x22, 0xa1, 2,
	0x15, 0, 0x25, 1, 0x75, 1, 0x95, 1, 0x09, 0x42, 0x81, 2,
	0x75, 7, 0x81, 3, 0x25, 9, 0x75, 8, 0x09, 0x51, 0x81, 2,
	0x05, 1, 0x26, 0xff, 0x0f, 0x75, 16, 0x09, 0x30, 0x81, 2,
	0x09, 0x31, 0x81, 2, 0xc0, 0x05, 0x0d, 0x09, 0x54, 0x25, 10,
	0x75, 8, 0x81, 2, 0xc0,
	/* Keyboard application, one modifier byte and one usage */
	0x05, 1, 0x09, 6, 0xa1, 1, 0x85, 2, 0x05, 7,
	0x19, 0xe0, 0x29, 0xe7, 0x15, 0, 0x25, 1, 0x75, 1, 0x95, 8,
	0x81, 2, 0x19, 0, 0x29, 0x65, 0x25, 0x65, 0x75, 8, 0x95, 1,
	0x81, 0, 0xc0,
};

static const u8 hid_desc[30] = {
	30, 0, 0, 1, sizeof(report), 0, 1, 0, 2, 0, 10, 0, 3, 0, 0, 0,
	4, 0, 5, 0, 0x08, 0x28, 0x9c, 0x50, 0, 1,
};

/* A second position avoids evdev filtering unchanged ABS values. */
static bool alternate;
module_param(alternate, bool, 0600);
static int packet;

static int inject(const char *val, const struct kernel_param *kp)
{
	int v;

	if (kstrtoint(val, 0, &v) || (v < 1 || v > 6) || irq <= 0)
		return -EINVAL;
	WRITE_ONCE(packet, v);
	return generic_handle_irq_safe(irq);
}

static const struct kernel_param_ops inject_ops = { .set = inject };
module_param_cb(inject, &inject_ops, NULL, 0200);

static int xfer(struct i2c_adapter *a, struct i2c_msg *m, int count)
{
	u8 *buf = m[0].buf;
	int v;

	transfers++;
	if (m[0].addr != 0x38 || reset_state != 1 ||
	    time_before(jiffies, reset_released + msecs_to_jiffies(110)))
		return -ENXIO;
	if (count == 2 && m[0].len == 2 && (m[1].flags & I2C_M_RD)) {
		if (get_unaligned_le16(buf) == 0 && m[1].len == sizeof(hid_desc))
			memcpy(m[1].buf, hid_desc, sizeof(hid_desc));
		else if (get_unaligned_le16(buf) == 1 && m[1].len == sizeof(report))
			memcpy(m[1].buf, report, sizeof(report));
		else
			return -EINVAL;
		return 2;
	}
	if (count != 1)
		return -EINVAL;
	if (m[0].flags & I2C_M_RD) {
		memset(buf, 0, m[0].len);
		v = READ_ONCE(packet);
		if (v >= 3 && m[0].len == 10) {
			put_unaligned_le16(5, buf);
			buf[2] = 2;
			buf[3] = v == 3 ? 8 : v == 4 ? 1 : 0;
			buf[4] = v == 3 ? 0x16 : v == 4 ? 0x29 : v == 5 ? 0x2a : 0;
		} else if (v && m[0].len == 10) {
			put_unaligned_le16(10, buf);
			buf[2] = 1;
			buf[3] = v == 1;
			put_unaligned_le16(alternate ? 1334 : 1234, buf + 5);
			put_unaligned_le16(alternate ? 2445 : 2345, buf + 7);
			buf[9] = 1;
		}
	} else if (m[0].len == 4 && get_unaligned_le16(buf) == 4 && buf[3] == 1) {
		WRITE_ONCE(packet, 0);
		generic_handle_irq_safe(irq);
	}
	return 1;
}

static u32 func(struct i2c_adapter *a)
{
	return I2C_FUNC_I2C | I2C_FUNC_SMBUS_EMUL;
}

static const struct i2c_algorithm algo = {
	.xfer = xfer,
	.functionality = func,
};

static int request_line(struct gpio_chip *chip, unsigned int offset)
{
	requests++;
	return 0;
}

static int reset_set(struct gpio_chip *chip, unsigned int offset, int value)
{
	if (offset != 20 || (value && reset_state != 0))
		return -EINVAL;
	reset_state = value;
	if (value)
		reset_released = jiffies;
	pr_info("FIXTURE_RESET=%d\n", value);
	return 0;
}

static int get_line(struct gpio_chip *chip, unsigned int offset)
{
	return 1;
}

static int to_irq(struct gpio_chip *chip, unsigned int offset)
{
	return offset == 77 ? irq : -EINVAL;
}

static void mask(struct irq_data *d) { }

static int set_type(struct irq_data *d, unsigned int type)
{
	if (conflict && type == IRQ_TYPE_EDGE_RISING)
		return 0;
	if (type != IRQ_TYPE_LEVEL_LOW)
		return -EINVAL;
	pr_info("FIXTURE_IRQ=level-low\n");
	return 0;
}

static const struct irq_chip sim = {
	.name = "latte-mock",
	.irq_mask = mask,
	.irq_unmask = mask,
	.irq_set_type = set_type,
};

static struct gpio_chip reset_chip = {
	.label = "INT33FF:01", .base = -1, .ngpio = 21, .owner = THIS_MODULE,
	.request = request_line, .direction_output = reset_set,
	.set = reset_set, .get = get_line,
};

static struct gpio_chip irq_chip = {
	.label = "INT33FF:03", .base = -1, .ngpio = 78, .owner = THIS_MODULE,
	.request = request_line, .get = get_line, .to_irq = to_irq,
};

static struct i2c_adapter adapter = {
	.owner = THIS_MODULE,
	.algo = &algo,
	.name = "latte-fake-i2c",
};

static void drop_chip(void *data)
{
	gpiochip_remove(data);
}

static int add_chip(struct device *dev, struct gpio_chip *gc)
{
	int ret = gpiochip_add_data(gc, NULL);

	if (ret)
		return ret;
	return devm_add_action_or_reset(dev, drop_chip, gc);
}

static int sim_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct i2c_client *client;
	int ret;

	if (!dmi_match(DMI_BOARD_NAME, "LATTE-I2C-QEMU") ||
	    !dmi_match(DMI_BIOS_VENDOR, "LATTE-I2C-TEST"))
		return -ENODEV;
	irq = devm_irq_alloc_desc(dev, NUMA_NO_NODE);
	if (irq < 0)
		return irq;
	irq_set_chip_and_handler(irq, &sim, handle_simple_irq);
	irq_clear_status_flags(irq, IRQ_NOREQUEST | IRQ_NOPROBE);
	if (conflict && irq_set_irq_type(irq, IRQ_TYPE_EDGE_RISING))
		return -EINVAL;
	ret = add_chip(dev, &irq_chip);
	if (ret)
		return ret;
	if (!noreset) {
		ret = add_chip(dev, &reset_chip);
		if (ret)
			return ret;
	}
	adapter.dev.parent = dev;
	device_set_node(&adapter.dev, dev_fwnode(dev));
	ret = devm_i2c_add_adapter(dev, &adapter);
	if (ret)
		return ret;
	if (occupied || alternate_addr) {
		if (alternate_addr && alternate_addr != 0x4a && alternate_addr != 0x4b)
			return -EINVAL;
		client = i2c_new_dummy_device(&adapter, alternate_addr ?: 0x38);
		if (IS_ERR(client))
			return PTR_ERR(client);
	}
	dev_info(dev, "FIXTURE_READY irq=%d\n", irq);
	return 0;
}

static const struct acpi_device_id sim_ids[] = {
	{ "LATX0001" },
	{ }
};

static struct platform_driver sim_driver = {
	.probe = sim_probe,
	.driver = {
		.name = "latte-mock",
		.acpi_match_table = sim_ids,
	},
};
module_platform_driver(sim_driver);
MODULE_DESCRIPTION("Diskless QEMU-only I2C6 controller fixture");
MODULE_LICENSE("GPL");
