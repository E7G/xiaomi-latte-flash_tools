// SPDX-License-Identifier: GPL-2.0-only
/* No host devices: only this module's private, synthetic I2C controller. */
#include <linux/dmi.h>
#include <linux/i2c.h>
#include <linux/module.h>
#include <linux/property.h>
#include <linux/unaligned.h>

static unsigned int flags = 0x229, rejected, reads;
static int milliamps = -836;
module_param(flags, uint, 0600);
module_param(milliamps, int, 0600);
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
