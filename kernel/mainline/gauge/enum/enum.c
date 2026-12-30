// SPDX-License-Identifier: GPL-2.0-only
#include <linux/acpi.h>
#include <linux/platform_device.h>
#include <linux/pwm.h>
#include "sim.h"

static int no_pwm(struct pwm_chip *chip, struct pwm_device *pwm,
		  const struct pwm_state *state)
{
	return 0;
}

static const struct pwm_ops no_pwm_ops = { .apply = no_pwm };

static int provide(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct i2c_adapter *adap;
	struct pwm_chip *chip;

	if (!dmi_match(DMI_BOARD_NAME, "LATTE-GAUGE-QEMU") ||
	    !dmi_match(DMI_BIOS_VENDOR, "LATTE-GAUGE-TEST"))
		return -ENODEV;
	if (acpi_dev_hid_uid_match(ACPI_COMPANION(dev), "80862289", NULL)) {
		chip = devm_pwmchip_alloc(dev, 1, 0);
		if (IS_ERR(chip))
			return PTR_ERR(chip);
		chip->ops = &no_pwm_ops;
		return devm_pwmchip_add(dev, chip);
	}
	adap = devm_kzalloc(dev, sizeof(*adap), GFP_KERNEL);
	if (!adap)
		return -ENOMEM;
	adap->owner = THIS_MODULE;
	adap->algo = &algorithm;
	strscpy(adap->name, "LATTE-TEST-GAUGE");
	adap->dev.parent = dev;
	device_set_node(&adap->dev, dev_fwnode(dev));
	return devm_i2c_add_adapter(dev, adap);
}

static const struct acpi_device_id ids[] = {
	{ "LATX0002" }, { "LATX0003" }, { "80862289" }, {}
};
static struct platform_driver sim_driver = {
	.probe = provide,
	.driver = { .name = "latte-gauge-enum", .acpi_match_table = ids },
};
module_platform_driver(sim_driver);
MODULE_DESCRIPTION("Diskless Mi Pad 2 tablet enumeration fixture");
MODULE_LICENSE("GPL");
