// SPDX-License-Identifier: GPL-2.0-only
/* QEMU-only file loading test. No bus access or firmware execution. */
#include <linux/device.h>
#include <linux/dmi.h>
#include <linux/firmware.h>
#include <linux/hex.h>
#include <linux/module.h>
#include <crypto/sha2.h>

static const struct {
	const char *name;
	const char *digest;
} blobs[] = {
	{ "brcm/brcmfmac4356-pcie.bin",
	  "ce4ed5a7389634c37c1920b0d70e12c4be17e43cc6f191800240c3aa02e20ca2" },
	{ "brcm/brcmfmac4356-pcie.clm_blob",
	  "8107aa3926c7a4ec35d8a0c508d5b563fa8b0b4a146aa912d6f3b2b4c06c1e4f" },
	{ "brcm/brcmfmac4356-pcie.Xiaomi Inc-Mipad2.txt",
	  "df28d50cf453d3e13a4125a2b2f80ffa48207e9562729edefdf30aa40e91d73d" },
	{ "brcm/BCM4356A2.hcd",
	  "a0043d2b08feca9541c72ddff7a14bd4a8811151aa0a1a19df575019cf608ca6" },
};

static unsigned int missing;
module_param(missing, uint, 0400);

static int __init board_fw_init(void)
{
	const struct firmware *fw;
	struct device *dev;
	u8 actual[SHA256_DIGEST_SIZE], expected[SHA256_DIGEST_SIZE];
	unsigned int i;
	int ret = 0;

	if (!dmi_match(DMI_BOARD_NAME, "LATTE-FW-QEMU") ||
	    !dmi_match(DMI_BIOS_VENDOR, "LATTE-FW-TEST") ||
	    !dmi_match(DMI_SYS_VENDOR, "Xiaomi Inc") ||
	    !dmi_match(DMI_PRODUCT_NAME, "Mipad2") || missing > 15)
		return -ENODEV;
	dev = root_device_register("latte-fw-test");
	if (IS_ERR(dev))
		return PTR_ERR(dev);
	for (i = 0; i < ARRAY_SIZE(blobs); i++) {
		ret = request_firmware_direct(&fw, blobs[i].name, dev);
		if (missing & BIT(i)) {
			if (!ret)
				release_firmware(fw);
			if (ret != -ENOENT) {
				ret = -EINVAL;
				break;
			}
			ret = 0;
			pr_info("RADIO_FILE=%u,absent\n", i);
			continue;
		}
		if (ret)
			break;
		sha256(fw->data, fw->size, actual);
		ret = hex2bin(expected, blobs[i].digest, sizeof(expected));
		if (ret || memcmp(actual, expected, sizeof(expected)))
			ret = -EBADMSG;
		if (!ret)
			pr_info("RADIO_FILE=%u,%zu,match\n", i, fw->size);
		release_firmware(fw);
		if (ret)
			break;
	}
	root_device_unregister(dev);
	if (!ret)
		pr_info("RADIO_COMPLETE=%u\n", missing);
	return ret;
}
module_init(board_fw_init);
static void __exit board_fw_exit(void) {}
module_exit(board_fw_exit);
MODULE_DESCRIPTION("QEMU-only Mi Pad 2 firmware file validation");
MODULE_LICENSE("GPL");
