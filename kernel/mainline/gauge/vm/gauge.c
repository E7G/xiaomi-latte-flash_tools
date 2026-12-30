// SPDX-License-Identifier: GPL-2.0-only
/* No host devices: only this module's private, synthetic I2C controller. */
#include <linux/dmi.h>
#include <linux/i2c.h>
#include <linux/module.h>
#include <linux/property.h>
#include <linux/unaligned.h>

static unsigned int flags = 0x229, rejected, reads;
static int milliamps = -836;
static bool other;
module_param(flags, uint, 0600);
module_param(milliamps, int, 0600);
module_param(other, bool, 0400);
module_param(rejected, uint, 0400);
module_param(reads, uint, 0400);

static int gauge_xfer(struct i2c_adapter *adap, struct i2c_msg *msgs, int count)
{
	u16 value;

	if (count != 2 || msgs[0].addr != 0x55 || msgs[1].addr != 0x55 ||
	    msgs[0].flags || msgs[0].len != 1 || msgs[1].flags != I2C_M_RD ||
	    msgs[1].len != 2) {
		rejected++;
		return -EIO;
	}

	switch (msgs[0].buf[0]) {
	case 0x06: value = 2981; break;
	case 0x08: value = 4100; break;
	case 0x0a: value = READ_ONCE(flags); break;
	case 0x0c:
	case 0x12: value = 5700; break;
	case 0x14: value = READ_ONCE(milliamps); break;
	case 0x16: value = 240; break;
	case 0x1e: value = 100; break;
	case 0x20: value = 100; break;
	case 0x2e: value = 6190; break;
	default:
		pr_info("GAUGE_UNKNOWN=0x%x\n", msgs[0].buf[0]);
		rejected++;
		return -EIO;
	}
	put_unaligned_le16(value, msgs[1].buf);
	reads++;
	return count;
}

static u32 gauge_func(struct i2c_adapter *adap)
{
	return I2C_FUNC_I2C;
}

static const struct i2c_algorithm algorithm = {
	.xfer = gauge_xfer,
	.functionality = gauge_func,
};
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
