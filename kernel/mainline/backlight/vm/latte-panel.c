// SPDX-License-Identifier: GPL-2.0-only
/* QEMU only: two synthetic LP8556 registers. Never access a real bus. */
#include <linux/acpi.h>
#include <linux/dmi.h>
#include <linux/i2c.h>
#include <linux/module.h>
#include <linux/platform_device.h>

static unsigned int level = 77, control = 0x83, reads, writes, invalid, configs;
static unsigned int fault;
module_param(fault, uint, 0600);
module_param(level, uint, 0600);
module_param(control, uint, 0600);
module_param(reads, uint, 0400);
module_param(writes, uint, 0400);
module_param(invalid, uint, 0400);
module_param(configs, uint, 0400);

static int panel_xfer(struct i2c_adapter *adap, u16 addr, unsigned short flags,
		      char rw, u8 reg, int size, union i2c_smbus_data *data)
{
	if (size != I2C_SMBUS_BYTE_DATA || addr != 0x2c || reg > 1) {
		invalid++;
		return -EIO;
	}
	if (rw == I2C_SMBUS_READ) {
		reads++;
		if (fault == reg + 1)
			return -EIO;
		data->byte = reg ? control : level;
	} else if (reg) {
		configs++;
		control = data->byte;
	} else {
		if (fault == 3)
			return -EIO;
		writes++;
		level = data->byte;
	}
	return 0;
}

static u32 panel_func(struct i2c_adapter *adap)
{
	return I2C_FUNC_SMBUS_BYTE_DATA | I2C_FUNC_SMBUS_I2C_BLOCK;
}

static const struct i2c_algorithm panel_algo = {
	.smbus_xfer = panel_xfer,
	.functionality = panel_func,
};

static int panel_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct i2c_adapter *adap;

	if (!(dmi_match(DMI_BOARD_NAME, "LATTE-PANEL-QEMU") &&
	      dmi_match(DMI_BIOS_VENDOR, "LATTE-PANEL-TEST")) &&
	    !(dmi_match(DMI_BOARD_NAME, "LATTE-I2C-QEMU") &&
	      dmi_match(DMI_BIOS_VENDOR, "LATTE-I2C-TEST")))
		return -ENODEV;
	adap = devm_kzalloc(dev, sizeof(*adap), GFP_KERNEL);
	if (!adap)
		return -ENOMEM;
	strscpy(adap->name, "latte-panel-vm");
	adap->owner = THIS_MODULE;
	adap->algo = &panel_algo;
	adap->dev.parent = dev;
	device_set_node(&adap->dev, dev_fwnode(dev));
	return devm_i2c_add_adapter(dev, adap);
}

static const struct acpi_device_id panel_ids[] = {
	{ "LATX0003" },
	{}
};

static struct platform_driver panel_driver = {
	.probe = panel_probe,
	.driver = {
		.name = "latte-panel",
		.acpi_match_table = panel_ids,
	},
};
module_platform_driver(panel_driver);
MODULE_DESCRIPTION("BL02 diskless VM fixture");
MODULE_LICENSE("GPL");
