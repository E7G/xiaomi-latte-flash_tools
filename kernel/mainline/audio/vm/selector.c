// SPDX-License-Identifier: GPL-2.0-only
/* Diskless ACPI test only. No SST driver, firmware load or audio I/O. */
#include <linux/dmi.h>
#include <linux/module.h>
#include <sound/soc-acpi.h>

#if IS_ENABLED(CONFIG_SND_SOC)
#error "The VM must not run an actual audio stack"
#endif
#include "selector.inc"
#include "match.inc"

static int __init run_probe(void)
{
	struct snd_soc_acpi_mach *mach;

	if (!dmi_match(DMI_BOARD_NAME, "LATTE-AUDIO-QEMU") ||
	    !dmi_match(DMI_BIOS_VENDOR, "LATTE-AUDIO-TEST"))
		return -ENODEV;

	mach = snd_soc_acpi_find_machine(snd_soc_acpi_intel_cherrytrail_machines);
	pr_info("AUDIO_SELECT=%s,%s,%s\n", mach ? mach->id : (u8 *)"-",
		mach ? mach->drv_name : "-", mach ? mach->fw_filename : "-");
	return 0;
}
module_init(run_probe);

static void __exit done_probe(void) {}
module_exit(done_probe);
