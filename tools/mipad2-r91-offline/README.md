# Mi Pad 2 7.2.15 R91 offline qualification

Diagnostic only: no device mount, network device in the guest, installer,
live state transfer, default-boot change, or hardware suspend. This kit is
not intended for any other variant or for 6.14.

## Trusted inputs

1. Get the exact R91 lab ALPM and manifest from the
   [kernel-only Actions recipe](https://github.com/E7G/xiaomi-latte-flash_tools/tree/mipad2-72-r91-pmc-resume-lab-20261209)
   and [its validated-source build run](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/48255275679).
   Verify the downloaded artifact ZIP against the GitHub Actions artifact
   digest. Pin the package SHA-256 independently of the manifest from
   that verified transport. The rejected predecessor and the workflow's
   generic release-ci build are not acceptable inputs.
2. Obtain the original cloud-produced LPAT31 fixture from
   [Actions run 46004200827](https://github.com/E7G/linux_latte/actions/runs/46004200827).
   Place its mipad2-72-lpat31.tar.zst and matching manifest.json in the
   same directory. The script checks the two exact hashes before it
   starts QEMU. This is a separate reference kernel, not a device dump.
   The same verified bytes are retained under
   [the historical non-latest LPAT31 cloud fallback](https://github.com/E7G/linux_latte/releases/tag/mipad2-7.2.15-lpat31-cloud-fallback-20261209)
   to survive Actions expiry. To verify its full member inventory and
   37 embedded-key module signatures independently, run:

       python3 -OB verify-lpat31-fixture.py /path/to/lpat31-fixture
3. On an Arch Linux x86_64 host, with a current trusted Arch keyring,
   prepare the package files and detached signatures listed in prepare-sdk.sh.
   The first directory contains the primary packages; the second contains
   mtools and mkinitcpio-busybox. The caches can be the same directory.
   Use the matching signed packages from the
   [official Arch package archive](https://archive.archlinux.org/packages/);
   the script verifies them and extracts them into a disposable SDK, not
   the host package database. It also uses the host's Python, OpenSSL,
   libarchive, coreutils, util-linux, zstd, kmod, Btrfs tools and the
   shared libraries for the installed host executables. Allow sufficient
   /dev/shm space for the disposable images and sufficient output space.

Example after checking transport hashes:

    bash replay.sh kernel-artifact.json "$PINNED_PACKAGE_SHA256" \
      /path/to/lpat31-fixture /var/cache/pacman/pkg /path/to/arch-cache \
      /path/to/new-r91-proof

The output path must not exist. Inspect incomplete output instead of
overwriting it. A completed replay produces pass.txt only after all three
independent checks:

- Fresh OVMF boot of the exact package with module signatures enforced,
  eleven signed modules loaded and an unsigned module rejected. Verify
  default-off and the ABI for both board PMC tracepoints.
- Check all 37 packaged modules against the embedded kernel certificate
  and reject modified module data. Match the trial bundle's bytes.
- Boot the verified trial in a private Btrfs disk using GRUB one-shot.
  Verify the second boot uses the exact LPAT31 fallback with unchanged
  saved default and consumed next_entry.

This proof does **not** verify an RTC alarm, actual S0i3 or physical resume.

## RTC return receipt audit (optional, after a physical trial)

The VM replay never suspends the tablet. If an exact physical trial later
returns with all three durable witness files, cross-check its raw PMC
S0i3/S0 timers against the software before/after measurements:

    python3 -OB rtc-return/audit-r91-return.py /path/to/evidence EXACT_BOOT_UUID EXACT_KERNEL_SHA256

This checks the same boot and the raw receipt hash, permits a valid
32-bit counter wrap, and refuses a sample outside its before/after arc.
It checks RTC and the separate virtual PME child evidence; it does not
treat a post-wait D3/PSS observation as a measurement inside residency.
A request without a return is not a measurement and is not retried.

The package/VM wiring was tested against the exact, known signed R90
ALPM as a positive control; the R91 entry point rejects that predecessor
before reserving an output directory. This does not establish R91 hardware
results. Offline timer fixture tests:

    python3 -OB rtc-return/test-audit-r91-return.py
