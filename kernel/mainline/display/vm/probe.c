// SPDX-License-Identifier: GPL-2.0-only
#include <linux/dmi.h>
#include <linux/module.h>
#include <linux/pci.h>
#include "map.inc"

/* Only descriptors are read. No hardware callbacks are invoked. */
struct i915_power_well_ops { u8 unused; };
const struct i915_power_well_ops i9xx_always_on_power_well_ops;
const struct i915_power_well_ops chv_pipe_power_well_ops;
const struct i915_power_well_ops chv_dpio_cmn_power_well_ops;
const struct i915_power_well_ops i830_pipes_power_well_ops;
const struct i915_power_well_ops hsw_power_well_ops;
const struct i915_power_well_ops gen9_dc_off_power_well_ops;
const struct i915_power_well_ops bxt_dpio_cmn_power_well_ops;
const struct i915_power_well_ops vlv_display_power_well_ops;
const struct i915_power_well_ops vlv_dpio_cmn_power_well_ops;
const struct i915_power_well_ops vlv_dpio_power_well_ops;
const struct i915_power_well_ops icl_aux_power_well_ops;
const struct i915_power_well_ops icl_ddi_power_well_ops;
const struct i915_power_well_ops tgl_tc_cold_off_ops;
const struct i915_power_well_ops xelpdp_aux_power_well_ops;
const struct i915_power_well_ops xe2lpd_pica_power_well_ops;

static bool expect_skip;
module_param(expect_skip, bool, 0400);

/* No PCI access: both the DRM and PCI objects below are synthetic. */
static struct intel_display display;
static struct drm_device drm;
static struct pci_dev pci;

enum variant {
	TABLET,
	OTHER_VENDOR,
	OTHER_ID,
	OTHER_SUBVENDOR,
	OTHER_SUBSYSTEM,
	OTHER_VLV,
	OTHER_BXT,
	HEADLESS,
	TABLET_AGAIN,
	VARIANT_COUNT,
};

static int check_map(enum variant v)
{
	struct i915_power_domains *domains = &display.power.domains;
	bool skip = expect_skip && (v == TABLET || v == TABLET_AGAIN);
	struct i915_power_well *pw;
	unsigned int bc = 0;
	int ret;

	memset(&display, 0, sizeof(display));
	display.drm = &drm;
	drm.dev = &pci.dev;
	pci.vendor = v == OTHER_VENDOR ? 0x1234 : 0x8086;
	pci.device = v == OTHER_ID ? 0x22b1 : 0x22b0;
	pci.subsystem_vendor = v == OTHER_SUBVENDOR ? 0x1d73 : 0x1d72;
	pci.subsystem_device = v == OTHER_SUBSYSTEM ? 0x1503 : 0x1502;
	display.platform.valleyview = v == OTHER_VLV;
	display.platform.broxton = v == OTHER_BXT;
	display.platform.cherryview = v != OTHER_VLV && v != OTHER_BXT;
	DISPLAY_RUNTIME_INFO(&display)->ip.ver = v == OTHER_VLV ? 7 : v == OTHER_BXT ? 9 : 8;
	DISPLAY_RUNTIME_INFO(&display)->pipe_mask = v == HEADLESS ? 0 : 7;

	ret = intel_display_power_map_init(domains);
	if (ret)
		return ret;
	ret = -EINVAL;
	if (v == HEADLESS) {
		if (!domains->power_well_count && !domains->power_wells)
			ret = 0;
		goto out;
	}

	for_each_power_well(&display, pw) {
		const struct i915_power_well_instance *inst =
			&pw->desc->instances->list[pw->instance_idx];
		const struct i915_power_domain_list *list = inst->domain_list;
		bool common = inst->id == VLV_DISP_PW_DPIO_CMN_BC;
		enum intel_display_power_domain d;
		int j;

		bc += common;
		for (d = 0; d < POWER_DOMAIN_NUM; d++) {
			bool expected = list && !list->count;

			for (j = 0; list && j < list->count; j++)
				if (d == list->list[j])
					expected = true;
			if (skip && common && d == POWER_DOMAIN_INIT)
				expected = false;
			if (test_bit(d, pw->domains.bits) != expected)
				goto out;
		}
		if (common && display.platform.cherryview &&
		    (test_bit(POWER_DOMAIN_INIT, pw->domains.bits) == skip ||
		     !test_bit(POWER_DOMAIN_AUX_B, pw->domains.bits) ||
		     !test_bit(POWER_DOMAIN_AUX_C, pw->domains.bits) ||
		     !test_bit(POWER_DOMAIN_PORT_DDI_LANES_B, pw->domains.bits) ||
		     !test_bit(POWER_DOMAIN_PORT_DDI_LANES_C, pw->domains.bits)))
			goto out;
	}
	if (bc == 1)
		ret = 0;
out:
	if (!ret)
		pr_info("MAP_CASE=%d wells=%d bc=%u skip=%d\n",
			v, domains->power_well_count, bc, skip);
	else
		pr_err("MAP_MISMATCH=%d\n", v);
	intel_display_power_map_cleanup(domains);
	return ret;
}

static int __init test_init(void)
{
	int v, ret;

	if (!dmi_match(DMI_BOARD_NAME, "LATTE-MAP-QEMU") ||
	    !dmi_match(DMI_BIOS_VENDOR, "LATTE-MAP-TEST"))
		return -ENODEV;
	for (v = 0; v < VARIANT_COUNT; v++) {
		ret = check_map(v);
		if (ret)
			return ret;
	}
	return 0;
}
module_init(test_init);

static void __exit test_exit(void)
{
}
module_exit(test_exit);
MODULE_DESCRIPTION("Diskless Mi Pad 2 display domain mapping test");
MODULE_LICENSE("GPL");
