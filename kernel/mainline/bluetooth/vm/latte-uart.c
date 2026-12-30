// SPDX-License-Identifier: GPL-2.0-only
/* A dummy serdev host. No transport, GPIO, HCI or radio operations. */
#include <linux/acpi.h>
#include <linux/dmi.h>
#include <linux/module.h>
#include <linux/platform_device.h>
#include <linux/serdev.h>

#if IS_ENABLED(CONFIG_BT)
#error "Use only in the dedicated VM with Bluetooth disabled"
#endif

static int latte_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct serdev_controller *ctrl;
	struct acpi_device *child;
	acpi_handle handle;
	int ret;

	if (!dmi_match(DMI_BOARD_NAME, "LATTE-UART-QEMU") ||
	    !dmi_match(DMI_BIOS_VENDOR, "LATTE-UART-TEST"))
		return -ENODEV;
	if (ACPI_FAILURE(acpi_get_handle(ACPI_HANDLE(dev), "BTH1", &handle)))
		return -ENOENT;

	child = acpi_get_acpi_dev(handle);
	if (!child)
		return -ENODEV;

	ctrl = serdev_controller_alloc(dev, dev, 0);
	if (!ctrl) {
		acpi_dev_put(child);
		return -ENOMEM;
	}

	/* Exercise the real ACPI resource lookup and serdev enumeration. */
	ret = serdev_controller_add(ctrl);
	pr_info("LATTE_UART present=%u add=%d child=%u\n",
		child->status.present, ret,
		!ret && ctrl->serdev && ACPI_COMPANION(&ctrl->serdev->dev) == child);
	acpi_dev_put(child);
	if (ret)
		serdev_controller_put(ctrl);
	else
		platform_set_drvdata(pdev, ctrl);

	return ret == -ENODEV ? 0 : ret;
}

static void latte_remove(struct platform_device *pdev)
{
	struct serdev_controller *ctrl = platform_get_drvdata(pdev);

	if (ctrl) {
		serdev_controller_remove(ctrl);
		serdev_controller_put(ctrl);
	}
}

static const struct acpi_device_id latte_ids[] = {
	{ "LATX0002" },
	{ }
};

static struct platform_driver latte_driver = {
	.probe = latte_probe,
	.remove = latte_remove,
	.driver = {
		.name = "latte-uart",
		.acpi_match_table = latte_ids,
	},
};
module_platform_driver(latte_driver);

MODULE_DESCRIPTION("Mi Pad 2 ACPI serdev enumeration fixture for QEMU");
MODULE_LICENSE("GPL");
