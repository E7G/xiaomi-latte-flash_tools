# Mi Pad 2 R93 / TZ00: verify the actual Arch package offline

This is a **kernel-only experiment**, not an installer. None of the commands
below accesses a tablet. Source: [Linux PR #122](https://github.com/E7G/linux_latte/pull/122),
exact commit `8a939526ede2b897f152d8d5265b84d79d741cff`.
The [build recipe](https://github.com/E7G/xiaomi-latte-flash_tools/tree/fb860e803b5f85d82290cb731eedfb24d346cd5e)
pins the Arch SDK image and archive. A fresh signing key means a new build
is not expected to have the same package, kernel or module hashes.

1. Take the **mipad2-r93-lab-alpm** Actions artifact, not the kernel repo's
   release-config artifact. Select a successful workflow_dispatch on recipe
   tag `mipad2-72-r93-tz00-lab-20261210`, SHA
   `fb860e803b5f85d82290cb731eedfb24d346cd5e`, workflow
   `.github/workflows/build-dnx.yml`. Compare the unmodified ZIP's SHA-256 to
   GitHub's artifact digest **before** extracting it. The ZIP contains the
   ALPM package, its .sha256, kernel-artifact.json and two SDK inventory files.
   Set ALPM_SHA256 to the package digest in this authenticated ZIP.
2. Download mipad2-72-lpat31.tar.zst and manifest.json from the
   [archived LPAT31 fallback](https://github.com/E7G/linux_latte/releases/tag/mipad2-7.2.15-lpat31-cloud-fallback-20261209)
   into their own directory. Both hashes are enforced independently in replay.sh.
3. Use an x86_64 Arch host with Python 3.11+, Bash, a trusted Arch keyring,
   QEMU-capable CPU (TCG is enough), libarchive, OpenSSL, util-linux,
   coreutils, btrfs-progs, kmod, zstd and compatible shared libraries.
   Supply the exact packages listed in prepare-sdk.sh **and their .sig files**
   in two caches: QEMU/GRUB/firmware/dependencies in the first, mtools and
   mkinitcpio-busybox in the second. The temporary guest disks use /dev/shm;
   the proof directory must not already exist.

From this directory run:

```sh
bash replay.sh /path/to/kernel-artifact.json "$ALPM_SHA256" \
    /path/to/lpat31 /path/to/pkg-cache /path/to/extra-cache /path/to/new-output
```

A successful replay writes pass.txt with the package, kernel and trial hashes.
It boots the exact ALPM in OVMF, checks registration of both the ACPI thermal
and BQ27xxx I2C drivers, loads 11 signed modules, rejects an unsigned module,
checks all 37 CMS signatures against the embedded key and rejects tampering.
It also boots the exported trial once on a private Btrfs GRUB image, then
boots LPAT31 and verifies the saved default was preserved.

**Physical evidence is separate.** QEMU has no Mi Pad 2 PMIC or calibrated
SYSTEMP2 sensor. The sibling tools/mipad2-r93-thermal/compare-tz00.sh in this
same tag checks the LPAT31 and R93 live readings on a connected Mi Pad 2.
Neither an offline pass nor a 90 C trip value validates a critical shutdown.
