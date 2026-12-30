// SPDX-License-Identifier: GPL-2.0-only
#include "sim.h"

static bool other;
module_param(other, bool, 0400);

static struct i2c_adapter adapter = {
	.owner = THIS_MODULE,
	.algo = &algorithm,
	.name = "LATTE-TEST-GAUGE",
};

static int __init gauge_init(void)
{
	struct i2c_board_info info = { I2C_BOARD_INFO("bq27520", 0x55) };
	struct i2c_client *client;
	int ret;

	if (!dmi_match(DMI_BOARD_NAME, "LATTE-GAUGE-QEMU") ||
	    !dmi_match(DMI_BIOS_VENDOR, "LATTE-GAUGE-TEST"))
		return -ENODEV;
	if (other)
		strscpy(info.type, "bq27510");
	ret = i2c_add_adapter(&adapter);
	if (ret)
		return ret;
	client = i2c_new_client_device(&adapter, &info);
	if (IS_ERR(client)) {
		i2c_del_adapter(&adapter);
		return PTR_ERR(client);
	}
	return 0;
}
module_init(gauge_init);

static void __exit gauge_exit(void)
{
	i2c_del_adapter(&adapter);
}
module_exit(gauge_exit);
MODULE_DESCRIPTION("Mi Pad 2 synthetic fuel gauge for diskless guests");
MODULE_LICENSE("GPL");
