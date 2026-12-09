# R92 / Mi Pad 2 battery-status candidate: offline verification

No installer, no physical disk/device, and no sleep test. Do not use a
release-ci or R91 kernel in place of the exact Arch ALPM.

1. Download the **mipad2-r92-lab-alpm** artifact from the
   [pinned build](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/48334080474).
   Compare the ZIP SHA-256 against the Actions artifact digest before unpacking;
   compare the ALPM SHA-256 against the verified archive's checksum.
   The [workflow tag](https://github.com/E7G/xiaomi-latte-flash_tools/tree/mipad2-72-r92-gauge-status-lab-20261209)
   rebuilds from E7G/linux_latte@48ef7933acd2a45f09ecb8949a33c60b5bba6a64.
   The signed modules belong to this build's kernel; never mix builds.
2. From the [non-latest LPAT31 release](https://github.com/E7G/linux_latte/releases/tag/mipad2-7.2.15-lpat31-cloud-fallback-20261209)
   place mipad2-72-lpat31.tar.zst and manifest.json in a fixture directory.
   replay.sh independently checks the two fixture hashes.
3. On x86_64 Arch, use the exact packages and matching detached signatures
   named by prepare-sdk.sh from a cache or the official Arch archive,
   and a trusted Arch keyring. The first cache supplies QEMU, OVMF and
   related packages; the second supplies mtools and mkinitcpio-busybox.
   The host needs Python 3, Bash, pacman-key, libarchive, OpenSSL, coreutils,
   util-linux, zstd, btrfs-progs, kmod and compatible shared libraries.
   Allow space in /dev/shm for temporary guest disks.

    bash replay.sh /path/to/kernel-artifact.json "$ALPM_SHA256" /path/to/lpat31 /path/to/pkg-cache /path/to/extra-cache /path/to/new-output

The script refuses a preexisting output. It boots the exact package with
OVMF, checks the BQ27xxx I2C driver registered (not a simulated BQ27520),
loads eleven signed modules and rejects an unsigned module, verifies all
37 module signatures against the embedded key, rejects tampering and checks
the exported candidate on a private Btrfs GRUB fixture with LPAT31 fallback.
Only after success is pass.txt written. This is not proof of actual battery
status, USB delivery, S0i3, or a hardware boot.

## Device read-only evidence

The sibling mipad2-r92-gauge directory contains capture-gauge.sh and
check-gauge.py. Run the former as root on the connected tablet, redirect its
stdout into a log, then run the parser against the expected uname -r. A
successful parse with overlap_count=0 is a regression control only; a
positive count requires agreeing FC, DSG and actual negative signed current.
No output from a disconnected transition is implied by the connected capture.
