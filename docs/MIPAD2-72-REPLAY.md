# Rebuild the Mi Pad 2 7.2 snapshots from GitHub

Use the build target for each component. Do not substitute an image kernel for the
kernel installed during the physical LPAT31 validation.

| Target | Source and behavior |
| --- | --- |
| LPAT31 kernel bundle | linux_latte source `3f4956789e34da213332510246d565920a23578c`, the original resolved configuration, LLVM 18 and the original list of 37 modules. The workflow checks the source, exact release, configuration, module inventory and signatures. |
| R4 USB and DNX preview | linux_latte source `dc91bb020245527cab80bae5cfc64c2b8079c9b2` built from source as `7.2.15-mipad2-integrated-r4`. The [archived Flash source](https://github.com/E7G/xiaomi-latte-flash_tools/tree/mipad2-7.2.15-r4-flash-archive-20261204) includes the seven reviewed changes beginning with combined commit `36783252f2837ea183e70caf61e142c58d08e6e9`. It uses the fresh-image GNOME profile, not a dump of any physical tablet. |
| 7.2.15 qualified-source USB and DNX preview | [R32 rebuild and limitations](../kernel/QUALIFIED_SOURCE_PREVIEW_7_2.md). It rebuilds the source physically booted as the combined qualification kernel, not the exact installed LPAT31 image or per-user tablet state. |

## R92: reproduce the battery status fix without the old PR branch

This is a kernel-only trial, **not** the default kernel, a DNX image or a
backup of per-user settings. [The physical test](https://github.com/E7G/linux_latte/pull/120#issuecomment-7575569580)
compared the same 720p playback on computer USB: when the BQ27520 asserted
both FC and DSG with negative average current, LPAT31 reported Full and R92
reported Discharging. This does not validate wall charging or unplug events.

**To reproduce the exact tested bytes:** download the [non-latest release](https://github.com/E7G/xiaomi-latte-flash_tools/releases/tag/mipad2-72-r92-gauge-status-lab-20261209).
In an empty directory:

```sh
gh release download mipad2-72-r92-gauge-status-lab-20261209 \
  -R E7G/xiaomi-latte-flash_tools -p r92-lab.zip
printf '%s  %s\n' f8707f19bf4d7e5a450bf7c9a78b8e7af2cc9e1e7c9cc250c23adbc1040d67a5 r92-lab.zip | sha256sum -c - &&
  bsdtar -xf r92-lab.zip &&
  sha256sum -c ./*.pkg.tar.zst.sha256
```

Use ALPM SHA-256 `cf8c0f27d73e11cb03563a27f8d1ba7cfe04086eaa368331df04c4fa074941a7`
and the [pinned offline verifier](https://github.com/E7G/xiaomi-latte-flash_tools/tree/7dc10808690aace22d70913655f63b47456fae6d/tools/mipad2-r92-offline).
Supply the [archived LPAT31 fallback](https://github.com/E7G/linux_latte/releases/tag/mipad2-7.2.15-lpat31-cloud-fallback-20261209)
and signed Arch SDK packages as described there. No checkout of the old
kernel PR branch or access to a tablet is needed for the VM checks.

**To build anew on GitHub:** use the immutable [recipe](https://github.com/E7G/xiaomi-latte-flash_tools/tree/ee3884df7c573de5b3188e0c5c969f06d80e726b).
It fetches kernel commit `48ef7933acd2a45f09ecb8949a33c60b5bba6a64`
and checks the completed source and [UEFI qualification](https://github.com/E7G/linux_latte/actions/runs/48333424976)
run records. It does not copy a kernel from the old PR branch.

```sh
gh workflow run build-dnx.yml -R E7G/xiaomi-latte-flash_tools \
  --ref mipad2-72-r92-gauge-status-lab-20261209 -f uefi_run=48333424976
```

A rebuild creates a new signing key. Verify the new package with its own
authenticated Actions digest; do not mix kernels and modules between runs.
For exact historical hashes even after the Actions artifact expires, use the
release above. Neither path changes the tablet's saved LPAT31 selection.

## R36: validated camera candidate

Build the pinned R36 source and the 7.2 USB/DNX **preview** from GitHub, without
a local source tree, local packages, or a connected tablet:

```bash
gh workflow run build-dnx.yml -R E7G/xiaomi-latte-flash_tools \
  --ref codex/mipad2-7.2-integrated \
  -f kernel_profile=r36 \
  -f kernel_commit=c534c236182f4b9dd87946bd8158e8f8bff84289
```

Leave `reuse_verified_r36_kernel` at its default (`false`) to rebuild the
signed ALPM from the pinned kernel source and Arch SDK. Artifact reuse is
optional and may stop working after the retained Actions inputs expire.
For the identical historical workflow source, use the
[`mipad2-7.2.15-r36-flash-20261203`](https://github.com/E7G/xiaomi-latte-flash_tools/tree/mipad2-7.2.15-r36-flash-20261203)
tag instead of the integration branch.

The [signed R36 package](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/46924244051)
passed isolated UEFI/GRUB. The [USB preview](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/46930710221)
reached userspace with the installer masked.
[Five physical R36 warm boots](https://github.com/E7G/linux_latte/pull/117#issuecomment-7354161055)
verified both cameras independently streamed and no startup chip-ID error
was observed. Each trial returned to the unchanged LPAT31 default. These
tests are not a cold-boot, suspend, camera-quality or installer-flash claim.

A separate [GitHub-only source rebuild](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/47353625469)
then produced a new signed R36 ALPM and a new USB/DNX preview without
reusing a kernel artifact. The [independent UEFI run](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/47359108897)
booted that exact package, loaded 11 signed modules, and rejected the
unsigned control. The image producer checked the Mi Pad 2 compact GNOME OSK.
The package and compressed USB SHA-256 values were
`add25cc4c6f42311815f59bf176f416b55f7d02a9c73041674e5f438c1cc6722` and
`dfc5bc46944457e84c6f6af48f0b7630080da2ff77cd649f13412865ec79512e`.
The [independent USB check](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/47362465587)
booted that exact compressed image in QEMU with the installer masked,
no real storage device attached, and networking disabled.

The rootfs normally follows the Arch repositories. The
[archival replay receipt](https://github.com/E7G/xiaomi-latte-flash_tools/pull/52#issuecomment-7353137035)
lists the 696 historical package versions, the snapshot dates and the two
exceptions. The [checked-in lock and offline verifier](../kernel/replay/R36-ROOTFS.md)
recover download URLs and exact byte digests for the non-kernel packages.
Build keys are generated per run and image metadata may differ.
A build is not a backup of the installed tablet or its settings.

## R32 and historical snapshots

For the R32 qualified-source image preview, use:

```bash
gh workflow run build-dnx.yml -R E7G/xiaomi-latte-flash_tools \
  --ref codex/mipad2-7.2-integrated \
  -f kernel_profile=r32 \
  -f kernel_commit=603f99209cba3fc41e697890f980f68873f94c52
```

Artifacts from this independent preview are not a physical device dump,
flash approval, or a replacement for LPAT31. The branch also retains the
separate verified Denial and native-AE Snapshot rebuild paths below.

For LPAT31, run from any directory with an authenticated GitHub CLI:

```bash
gh workflow run mipad2-72-daily.yml -R E7G/linux_latte \
  --ref mipad2-7.2.15-lpat31-cloud-fallback-20261209 -f variant=lpat31
```

For the historical R4 preview, the [exact Flash archive tag](https://github.com/E7G/xiaomi-latte-flash_tools/tree/mipad2-7.2.15-r4-flash-archive-20261204)
retains the old workflow and its [original run](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/46004590553)
for reference. It is not a runnable replay: the old workflow requires a
linux_latte source branch that is no longer exposed. Use R32 or R36 for
rebuilding; do not substitute a different R4 source.

After successful runs, download the artifacts using
`gh run download <run-id> -R <owner/repo> -D <empty-directory>`.
The [tag-based source rebuild](https://github.com/E7G/linux_latte/actions/runs/48258475468) passed.
The [long-lived LPAT31 cloud fallback release](https://github.com/E7G/linux_latte/releases/tag/mipad2-7.2.15-lpat31-cloud-fallback-20261209)
retains the exact signed bundle and input configuration beyond Actions
artifact expiry. It is a verification/replay fixture, not an installer or
a physical tablet backup. Rerunning the pinned build can produce a
different module-signing certificate; use the archived bytes when an
exact fallback digest is required.

Use the LPAT31 bundle's SHA-256 file or the USB image's SHA-256 file to verify
downloads. The one-click folder contains its own `SHA256SUMS`. The R4 receipt
records both source pins, the kernel package hash, the rootfs package inventory,
the Arch container digest, Platform-Tools checksum and public preview certificate.
Actions artifacts expire; the pinned source refs and build instructions are the
long-term way to rebuild them.

The scope is source and behavior reproduction, not bit-for-bit identity:
module signing identities are generated per build; the R4 preview also uses a
new EFI test identity and the rolling Arch repositories and Android Platform-Tools
distribution. The preview certificate is not the key enrolled on a physical
tablet and no signing private keys or physical-device files are needed or uploaded.
This workflow does not flash hardware or reproduce a user's installed desktop data.

## Physical desktop and camera

The GNOME image preview and the tablet's Denial session are separate.
The [original QuickTile replay](https://github.com/E7G/linux_latte/actions/runs/44244515448)
is still available for its pinned source:

```bash
gh workflow run mipad2-quicktile-desktop-build.yml -R E7G/linux_latte \
  --ref codex/mipad2-72-denial-replay
```

### Current physical Denial DPMS fix

The installed compositor is the [exact one-file DPMS port](https://github.com/E7G/denial/tree/mipad2-dpms-installed-base-20261204)
at `0e404139abd6c306bc193142b5e8b65aeacfc702`, based on the tablet's
previous `deniald` source `fee449dfcbfce7b994ba1bd8930f57751494a9e5`.
Rebuild the replacement ELF without a local checkout or retained build artifact:

```bash
gh workflow run 422204853 -R E7G/linux_latte \
  --ref mipad2-denial-dpms-compositor-20261204
```

The [pinned compositor recipe](https://github.com/E7G/linux_latte/tree/mipad2-denial-dpms-compositor-20261204)
builds only `deniald`. Look for the `mipad2-dpms-compositor-0e404139abd6c306bc193142b5e8b65aeacfc702`
artifact, and run `sha256sum --check SHA256SUMS` inside the downloaded
directory. These checks are per run; the ELF that was actually installed came
from [the qualified build](https://github.com/E7G/linux_latte/actions/runs/47362509064)
and had SHA-256 `58bbaca4aca6a80088af53b7b2eb5bfc9249931835ea5458af8321fc2068cff0`.

This is a replacement for the original non-packaged Denial executable on the
matched installed stack, not a fresh desktop or image installer. Keep the
existing Flutter engine, application AOT and ICU data, portal and settings.
The [physical result and rollback record](https://github.com/E7G/denial/pull/1#issuecomment-7416049789)
documents the unchanged assets and original `deniald.pre-dpms-52346c25`
backup. In the set-and-destroy test, the original handled neither mode (0/4
off and 0/4 on); the replacement handled both (4/4 off and 4/4 on). The
replacement remained active after a normal LPAT31 boot with USB configured
and the original GRUB files unchanged. This does not turn DPMS into a
system-suspend fix.

The tablet's currently active Snapshot executable is **native-AE r6**,
source `db794b2fe85c72dd77710880bbc45ca3909ace1a`, not the earlier
15 fps installation candidate. Rebuild it with the
[Snapshot replay workflow](https://github.com/E7G/snapshot/blob/codex/mipad2-72-snapshot-replay/docs/MIPAD2-72-REPLAY.md).
The [native-AE launcher fixture](fixtures/mipad2-camera-launch-native-ae-r6)
records the live launcher after the bounded focus-startup change. It uses
the [qualified focus helper](https://github.com/E7G/xiaomi-latte-flash_tools/blob/b57ba7ab486dfc251c199463efb6636e22507b28/device_files/mipad2-camera-init-focus)
from PR #45. The fixture is not automatically included in the DNX image and
does not replace the image's default camera target.

### Native-AE cloud artifact against the physical LPAT31 runtime

[Snapshot run 46109195747](https://github.com/E7G/snapshot/actions/runs/46109195747)
built the same native-AE source. Its archive SHA-256 is
`7fa71e0b63832ebb7e7439df1265e80df10515889afc8ecb39b303082b6bbede`.
Its executable SHA-256 is
`5ea70f161f3cc4b6503030c890c39c64780ab001045072fe2d29c46d3ee718d9`,
not the installed
`f16944d2b075af0ad6aa75e465036a5520fb00a74b0180d4bf433968f6a6b3d6`.
Hashes identify this run, not every future rebuild of the source.

The signed-host connection used private tablet tmpfs to check the exact cloud
binary without entering the app. The system loader resolved the same 136
entries for the cloud and installed executables; both were x86-64 with the
system interpreter and no RPATH/RUNPATH. Relocation checks found no missing
libraries or undefined symbols on LPAT31 with GStreamer 1.28.7-1.
The GLib schema XML and GResource were byte-identical to the installed ones;
the extracted schema passed strict GLib validation.

No Snapshot main, camera stream, or restart was run. The ISP was runtime
suspended before and after, the temporary files were removed, and the live
launcher was not changed. This is evidence for the actual userspace ABI and
resource inputs, not new front/rear image-quality, frame-interval, or
successful-preview qualification of the cloud executable. The independent
USB/DNX preview still uses the stock application.

Do not erase signing/trust backups, local hardware-test evidence, rollback
media, or the tablet's per-user configuration on the assumption that these
builds recreate them. This procedure only replaces the listed build inputs.
