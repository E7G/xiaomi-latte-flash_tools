#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Read-only HCI identification on an isolated synthetic sysfs tree."""
from pathlib import Path
import subprocess
import tempfile

source = (Path(__file__).resolve().parent.parent / "check.sh").read_text()
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    sys = root / "sys"
    script = root / "check.sh"
    script.write_text(source.replace("/sys/", "./sys/").replace("/proc/cpuinfo", "./cpuinfo")
                      .replace("$(uname -r)", "7.4.0").replace("$(uname -m)", "x86_64"))

    def put(path, data):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(data + "\n")

    def expect(label, rc, pattern):
        result = subprocess.run(["sh", script], cwd=root, capture_output=True, text=True)
        if result.returncode != rc or pattern not in result.stdout + result.stderr:
            raise ValueError(label, result)
        print("PASS:", label)

    put(root / "cpuinfo", "vendor_id : GenuineIntel\ncpu family : 6\nmodel : 76")
    put(sys / "class/dmi/id/sys_vendor", "Xiaomi Inc")
    put(sys / "class/dmi/id/product_name", "Mipad2")
    dev = sys / "bus/acpi/devices/BCM2E9C:00"
    put(dev / "path", r"\_SB_.PCI0.URT1.BTH1")
    put(dev / "hid", "BCM2E9C")
    put(dev / "status", "0")
    expect("hidden", 2, "CANDIDATE:")
    client = sys / "bus/serial/devices/serial0-0"
    put(client / "uevent", "MODALIAS=acpi:BCM2E9C:")
    (client / "firmware_node").symlink_to(dev)
    (dev / "physical_node").symlink_to(client)
    expect("already enumerated, raw STA zero", 3, "not bound")
    driver = client / "driver"
    driver.symlink_to("/drivers/other")
    expect("unrelated driver", 3, "not bound")
    driver.unlink()
    driver.symlink_to("/drivers/hci_uart_bcm")
    hci = sys / "class/bluetooth"
    for name, target in (("hci0", sys / "usb"), ("hci1bad", client)):
        (hci / name).mkdir(parents=True)
        (hci / name / "device").symlink_to(target)
    expect("USB and malformed nodes", 3, "no onboard HCI")
    for name in ("hci5", "hci6"):
        (hci / name).mkdir()
        (hci / name / "device").symlink_to(client)
        if name == "hci5":
            expect("onboard alongside USB", 0, "BOUND: hci5 hci_uart_bcm")
    expect("duplicate onboard HCI", 1, "multiple onboard HCI")
    put(client / "uevent", "MODALIAS=acpi:BCM2E9D:")
    expect("foreign modalias", 1, "unexpected serial modalias")
    (client / "firmware_node").unlink()
    expect("already a physical node", 1, "physical node")
