#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Derive a build-only ML2 recipe in a private directory. Never edit pinned ML1 inputs."""
from pathlib import Path
import hashlib
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
BASE = HERE.parent
ML1 = "7.4.0-mipad2-ml1"
ML2 = "7.4.0-mipad2-ml2"
PINS = {
    "build.sh": "ecc78832cdba4c46ed5a7db3d30f7a852abfdbf735f3b3d3c090a610ab0d2b43",
    "SHA256SUMS": "49053c381d04b6c6721f148e49908f20c34222117c884ea5f67a1718e128be88",
    "arch/verify-pair.py": "c3341b9bbbd7936d5b8a9d598989f8f4ef3aa00034fa56236580de6141a853ca",
    "arch/test-pair.py": "229f1369436781fa72e2a0847af4863d19145892073f85770b407549c317808e",
    "arch/test-pci.py": "49cb75b2fc9bf704669feca862fdd8e00a1e4405ed038611b6666fa1b1b9dab5",
    "arch/pci-aliases.txt": "a01169510279423a30cd82e3d701777b18e98548364ea994937d16517ae957b9",
}


def checksum(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def replace(path, old, new):
    text = path.read_text()
    if text.count(old) != 1:
        raise ValueError(f"Unexpected {path.name} template: {old!r}")
    path.write_text(text.replace(old, new))


def derive(dst):
    for name, expected in PINS.items():
        if checksum(BASE / name) != expected:
            raise ValueError(f"Requalify modified base first: {name}")
    subprocess.run(["sha256sum", "-c", "--quiet", "SHA256SUMS"], cwd=BASE, check=True)
    dst.mkdir(mode=0o700)
    sources = [s.split("  ", 1)[1] for s in (BASE / "SHA256SUMS").read_text().splitlines()]
    # No menu, installer, USB image or physical trial tool is generated for ML2.
    skip = {"tools/menu.py", "tools/preflight.sh", "tools/test-menu.sh", "tools/boot-vm.sh"}
    files = sorted((set(sources) | PINS.keys()) - skip - {"SHA256SUMS"})
    for name in files:
        (dst / name).parent.mkdir(exist_ok=True, parents=True)
        shutil.copyfile(BASE / name, dst / name)
    for name in ("build.sh", "tools/package.sh", "arch/test-pci.py", "arch/verify-pair.py"):
        replace(dst / name, ML1, ML2)
    verify = dst / "arch/verify-pair.py"
    verify.write_text(verify.read_text().replace("ML1", "ML2"))
    replace(dst / "tools/modules.py", "-mipad2-ml1", "-mipad2-ml2")
    config = dst / "mipad2_defconfig"
    replace(config, 'CONFIG_LOCALVERSION="-mipad2-ml1"\n', "")
    replace(config, "CONFIG_LTO_CLANG_THIN=y\n", "")
    config.write_text(config.read_text() + (HERE / "ml2.config").read_text())
    audit = dst / "tools/config.sh"
    replace(audit, "-mipad2-ml1", "-mipad2-ml2")
    extra = """RUST ANDROID_BINDER_IPC_RUST LTO_NONE DEBUG_INFO_DWARF5 MODVERSIONS
               GENDWARFKSYMS EXTENDED_MODVERSIONS NAMESPACES UTS_NS IPC_NS USER_NS
               PID_NS NET_NS SECCOMP_FILTER CGROUPS CGROUP_PIDS MEMFD_CREATE TMPFS
               OVERLAY_FS SQUASHFS BRIDGE NF_TABLES""".split()
    checks = "".join(f"need 'CONFIG_{key}=y'\n" for key in extra)
    checks += """need 'CONFIG_ANDROID_BINDER_DEVICES="binder,hwbinder,vndbinder"'\n"""
    replace(audit, 'exit "$fail"', checks + 'exit "$fail"')
    replace(dst / "build.sh", "kmake -s olddefconfig", "kmake -s rustavailable\nkmake -s olddefconfig")
    with (dst / "objects.list").open("a") as out:
        out.write("drivers/android/binder/\n")
    (dst / "SHA256SUMS").write_text("".join(f"{checksum(dst / n)}  {n}\n" for n in files))


if __name__ == "__main__":
    derive(Path(sys.argv[1]))
