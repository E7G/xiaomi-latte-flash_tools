# Mi Pad 2 7.2.15 qualified-source image preview

This is a disposable build preview, not a default image change. The stable
Arch/CachyOS branches and the physical tablet's LPAT31 default are unchanged.
Do not flash these preview artifacts to the current tablet.

## Rebuild from GitHub

1. Select **Build Mi Pad 2 7.2.15 qualification image preview**
   (`.github/workflows/build-dnx.yml`) at the `codex/mipad2-7.2-integrated` ref.
2. Set `kernel_profile=r32` and assert the kernel commit
   `603f99209cba3fc41e697890f980f68873f94c52`. The source pin does not follow
   a kernel branch head. Leave kernel reuse off for a fresh source build.
3. Download the kernel package, the non-secret provenance receipt, or the
   explicitly labeled USB/DNX preview artifacts from the completed run.

The pinned [kernel source](https://github.com/E7G/linux_latte/commit/603f99209cba3fc41e697890f980f68873f94c52)
was built, booted once on the physical tablet and returned to stable LPAT31.
The [full kernel build](https://github.com/E7G/linux_latte/actions/runs/46109996857)
and [qualification note](https://github.com/E7G/linux_latte/blob/36c31988d3ed5cb3064f09936a17da7e327a35a1/fix_file/tests/mipad2-72-release-qualification.md)
record its scope. The flash workflow rebuilds the same source for the ALPM
package `linux-latte-integrated-7-2` with distinct release
`7.2.15-mipad2-integrated-r32`. It does not copy the tablet's actual LPAT31
kernel or the qualification kernel's exact bytes. The charger-specific
candidate and later sleep changes are intentionally not in this source pin.

## Build boundary

- The kernel producer uses the digest-pinned x86-64 official Arch container
  and the signed [Arch Linux Archive](https://wiki.archlinux.org/title/Arch_Linux_Archive)
  repository snapshot for 2026-11-25. The package and its receipt come from
  public inputs, not directories, packages or signing keys on the PC.
- The image consumer verifies the produced package's SHA and commit before
  touching a runner's NBD device. The resulting rootfs must contain exactly
  one kernel module release and the matching, embedded source provenance.
- The receipt carries the kernel SDK's package versions and pins, kernel
  artifact manifest, image input commit, rootfs package list, platform-tools
  digest and preview public certificate. Private signing material is not
  published. The independently generated preview key is not that of the
  tablet; no firmware enrollment is requested.
- The DNX package uses Google's versioned Windows Platform-Tools 37.0.3
  archive, not the moving `latest` alias. Its SHA-256 matches the historical
  successful R4 preview receipt. The download/cache is checked before NBD
  or image generation and checked again before unpacking; the new receipt
  records the immutable URL, version and digest. No Fastboot command runs
  during the input check.
- This is not a claim of byte-identical images. Signatures, image metadata
  and the rootfs's live Arch/third-party packages can differ. The image uses
  the stock Snapshot application with the launch helper; the tablet's
  separately sourced native-AE Snapshot deployment and optional GStreamer
  experiment are not bundled here.
- A successful build and read-only image inspection do not prove that this
  image has booted on real hardware. Keep the existing verified LPAT31
  default and recovery entries during separate device qualification.

## Verified input and kernel outputs

- [R32 build 46117291288](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/46117291288)
  produced the native ALPM kernel package with SHA-256
  `d7e2791f5e1d5c449213ecbe4ebd5629da4181c45e0cfddcc908b3024da40b47`.
  An independent Arch package query and payload/manifest check passed.
  It contains 37 compressed modules; all 19 explicitly checked board
  configuration options match the previously booted qualification build.
  The Arch build uses Clang/LLD 23.1.5, not the Ubuntu 18.1.3 toolchain
  of the earlier physical qualification. The R32 binary itself has
  not been booted on the tablet.
- [Windows input run 46119224717](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/46119224717)
  passed four fetch/cache and 35 kernel-handoff fixture tests. It fetched
  Google's versioned 37.0.3 archive, verified the SHA-256 against the
  historical successful R4 receipt, and checked the ZIP and revision
  without executing Fastboot.
- The R32 kernel was built before the new Fastboot gate was committed.
  The full image run and the Fastboot-input qualification are separate
  receipts, not a claim that the original image run used the new gate.

## R32 package boot and remaining USB-image gate

[Package VM run 46120201235](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/46120201235)
booted the exact ALPM package's kernel (SHA-256
`a23bb6597fc269825ec356d60bc2dca34de95a4cfd08bbb32163ed8d884d010e`)
through isolated OVMF/GRUB. It reported R32 and the default-off PMC event,
rejected an EROFS control with only its signature removed, and loaded 11
original signed modules with enforcement active. The guest had no network,
production storage or real Mi Pad 2 peripherals; this proves the packaged
kernel boot, not image boot, Secure Boot enrollment or hardware parity.

For a newly rebuilt R32, dispatch the package or USB VM workflow from
`codex/mipad2-7.2-integrated` with `kernel_profile=r32` and all three inputs:
`producer_run` (the new build run ID), `producer_sha` (the exact Flash Tools
checkout commit), and `artifact_sha256` (from the producer's ALPM manifest or
USB checksum receipt, respectively). The verifier checks the exact publishing
job before downloading. Leaving all three inputs blank selects the original
retained R32 baseline while those artifacts are still available.

After the complete USB artifact is available, you can alternatively invoke
`scripts/boot_r32_usb_preview_vm.sh IMAGE.img.xz SHA256 EMPTY_OUTPUT_DIR`
on a Linux validation host with the isolated VM tools. It checks the XZ
hash, GPT and image size, then instruments only a disposable raw copy's
GRUB menu for serial output. The original EFI binary, kernel,
root UUID, subvolume and initramfs are retained. The virtual board is
not identified as Mi Pad 2, the installer is masked, the VM has no
eMMC and no host disk is attached. This distinguishes actual image
firmware-to-userspace boot from the narrower package smoke test.

## Completed USB/DNX publication and virtual userspace boot

[Full build 46117291288](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/46117291288)
published the R32 kernel package, USB image, DNX preview and provenance
receipt. The original image used the same Platform-Tools archive bytes
now pinned by the separate input gate. Its USB XZ SHA-256 is
`13fb799feb7e7ea1827511a71c8b088a6514b592463c339543145433169d9c3a`.

[USB VM run 46121085850](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/46121085850)
verified that exact compressed artifact, preserved the EFI binary and
the original kernel/initramfs and Btrfs root selection, and booted its
diagnostic copy through OVMF/GRUB into the R32 kernel and `mipad2 login:`.
The preview installer was masked and there was no guest eMMC, live disk
or network. This is a rootfs boot result, not a flash/install, GNOME
session, user-data restore or physical Mi Pad 2 boot result. These
products remain labeled not for production.

The actual rootfs uses GNOME Shell 51.1 and stock Snapshot 51.0. The
producer log directly reports skipping the compact on-screen keyboard
patch because the old helper supports only GNOME Shell 50.x. Merely
finding the helper and Pacman hook in the image does not qualify the
compact keyboard on 51.1. The official signed Arch 51.1 resources still
contain the four-row default/shift layout and the three keyboard theme
files, so a version-specific resource test is available for the next
compatibility change. Neither this gap nor the separate native-AE
application was resolved by reaching the console login prompt.

## GNOME 51.1 userspace follow-up

The new keyboard helper accepts the exact Arch GNOME Shell 51.1 package
`1:51.1-1` and checks the signed stock-resource digests before modifying
anything. It preserves the four-row extended input and the old width and
spacing adjustments without dropping unrelated resources. Other 51.x
packages are not assumed compatible; the legacy 50.x profile remains.
The full image workflow now compares the installed resources with the
complete plan in read-only mode. This supplements, not replaces, a
real graphical touch-keyboard test.

For a userspace-only rebuild, keep the same `kernel_commit` and pass
`-f reuse_verified_r32_kernel=true` to the documented DNX workflow.
This opt-in still verifies the original run, immutable package SHA and
current package handoff, but avoids rebuilding the VM-qualified R32
kernel. It requires that the old artifact is still retained. Leave the
option off to rebuild from the pinned source and SDK after it expires.
Neither choice modifies the physically installed LPAT31.

[Stock-resource test 46121998421](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/46121998421)
passed on the official Arch 51.1 assets, both normally and under optimized
Python. The exact two layouts and three theme CSS assets changed; all
other resource paths and bytes matched stock. Widths and offsets scale
without changing key labels or actions. The test also covers read-only
verification, idempotent reapplication, wrong stock digest, unknown
versions and rollback after simulated failure of the second write.
[Image run 46122185819](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/46122185819)
passed the immutable R32 package handoff with compilation skipped and
completed its USB and DNX preview outputs. Its read-only check of the
actual rootfs reported `Mi Pad 2 compact GNOME OSK verified`. The receipt
confirms GNOME Shell 51.1, unchanged R32 package bytes and pinned Windows
Platform-Tools 37.0.3.

[Independent USB boot 46123505620](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/46123505620)
verified the USB XZ SHA-256
`c6f06a54c2d3482de4b671f37e64eb5a41648addb5b299586410f0332ddc5c88`.
The receipt contains the EFI loader hash, GRUB marker, R32 kernel version
and `mipad2 login:` with exit status 0. Only the disposable VM copy used
serial and multi-user boot arguments; the USB installer was masked and
QEMU had no network or real eMMC. The previous USB artifact retains its
separate historical evidence. The live tablet was not modified; graphical
touch interaction remains unqualified.

## R33 consolidated-source preview (opt-in)

**R33 is a VM/replay artifact only.** A physical one-shot reached Linux and
panicked during the RT5659 ACPI lookup; LPAT31 recovered automatically.
The fixed lookup is tracked in [Linux PR #111](https://github.com/E7G/linux_latte/pull/111).
Do not boot or install R33 on a Mi Pad 2.

After Linux PR #109, the consolidation is pinned at
[d7734a959ba853ddec3e05ec93af04c2383c9a87](https://github.com/E7G/linux_latte/tree/mipad2-7.2.15-consolidated-20261202).
The R33 profile requires the exact successful source
[build](https://github.com/E7G/linux_latte/actions/runs/46634490786) and
[UEFI one-shot/fallback test](https://github.com/E7G/linux_latte/actions/runs/46755246015)
before using that SHA in the same pinned Arch toolchain:

    gh workflow run build-dnx.yml -R E7G/xiaomi-latte-flash_tools \
      --ref codex/mipad2-7.2-integrated -f kernel_profile=r33

The optional kernel_commit input is an exact SHA assertion, not a way
to select unsupported code. R33 always builds from source. It cannot
reuse the old R32 package. The workflow compares the installed release and
source SHA against the profile in the actual rootfs and publishes the
selected profile as part of the receipt. Its USB, DNX and receipt artifact
names gain an -r33 suffix. The default remains r32, with unchanged
inputs for R32 reproduction and unchanged legacy R32 artifact names.

The earlier UEFI validation used the consolidated CI kernel. It does not
qualify the new separately compiled Arch package, the R33 rootfs or the
physical board. Treat R33 as **not for production**, even after a build
succeeds. It does not replace the current LPAT31 installation or alter
the legacy Arch/CachyOS branch.

### Independently boot the R33 artifacts

After the kernel producer succeeds, download the package artifact
xiaomi-latte-cachyos-kernel. Verify the package SHA-256 against the run's
manifest and supply that digest to the existing package VM workflow. After
the DNX job succeeds, verify the USB .img.xz checksum and use its distinct
digest in the USB VM workflow. For either workflow use kernel_profile=r33,
producer_run=<image run ID>, producer_sha=<exact Flash Tools commit>,
and artifact_sha256=<package or USB SHA-256>.

The workflows keep their old filenames
mipad2-72-r32-package-vm.yml and mipad2-72-r32-usb-rootfs-vm.yml so existing
R32 replay commands still work. The default R32 consumes only its previous
pinned inputs. R33 additionally checks producer identity, run and upload
status and boots the exact selected release. Its USB verifier requires
the installer mask in the actual guest kernel command line before it
accepts a userspace result. These VMs have no tablet, real disks or network.

### Kernel-only R33 payload for a separate boot slot

A passing R33 package VM run exports mipad2-r33-kernel-trial-not-an-installer
with an inert tar archive and SHA256SUMS. It contains the exact R33 kernel,
config, 37 packaged modules, module metadata and a file-by-file provenance
manifest. It does not contain an initramfs, boot menu, signing key, package
hooks, installer, or the unsigned VM test control. Export is refused if the
VM did not boot the same package and kernel digest under module enforcement.

Use the distinct R33 release for any future side-by-side hardware trial:
the Ubuntu qualification artifact's release-ci name is also used by a
previous trial, so those modules must not be substituted for one another.
No slot is installed or armed by this workflow. A physical test still needs
an independently generated initramfs matching the tablet and one-shot
rollback validation. The existing LPAT31 default is not changed.

The same job also reads the emitted tar back without unpacking it. This
independent check rejects unexpected or duplicate paths and verifies each
member against the manifest, the exact R33 identity and the independently
supplied package digest. It publishes verified-payload.json beside
SHA256SUMS. Run the same read-only check on a downloaded tar:

    python3 scripts/verify_mipad2_trial_bundle.py mipad2-r33-kernel-trial.tar \
      --archive-sha256 <trial-archive-digest> --package-sha256 <verified-ALPM-digest>

### Published R33 verification receipts

- [Full source build and preview publication](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/46757491959):
  Flash Tools commit `cfc1a907a384add40b887c18f8a53bdc114b5ee4` rebuilt
  the pinned Linux source, verified the installed kernel and the compact
  GNOME Shell 51.1 keyboard resources, and published separate USB and DNX
  outputs. The USB XZ SHA-256 is
  `53ddd960648c56d85cf00bafd78ce20f1458fc7109ccac4cc0c728a8fb35fcd9`.
- [Independent package boot](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/46762915987):
  ALPM SHA-256
  `85ad3fa038a6240390a17d91c0faac31889e93126c606783464dcde38977496d`;
  bzImage SHA-256
  `43d792f350d5c1fda0ba66e022ab12e4c9974cbd31eeb02b8c3d796ca2359c2c`.
  The VM loaded 11 original signed modules, rejected an unsigned control,
  and exported a kernel-only trial tar with SHA-256
  `3312f9890da96b7da702af7007055701be4dd7fcc65612f3539dea694d3df206`.
  Its 42 payload files include all 37 original packaged modules.
- [Independent USB rootfs boot](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/46765562114):
  the verifier booted a disposable copy of the exact USB XZ above through
  OVMF/GRUB to `7.2.15-mipad2-integrated-r33` and the login prompt. The
  kernel command line masked the installer, and no real storage or
  network was attached. This is not a DNX deployment or an EFI trust-chain
  test on the physical Mi Pad 2.
- Retained R32 producer artifacts still pass the updated
  [package](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/46758724507)
  and [USB](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/46758784369)
  verifiers. R32 remains the default profile.

These Actions artifacts have finite retention. The GitHub instructions
above rebuild from the source and toolchain pins, not from those expired
binary artifacts. Rebuilt image hashes can differ for the reasons in
the build boundary.

### Existing R32/R33 images: initramfs preset migration

The published R32 and R33 images used a release-specific kernel filename
in their generated `linux-latte-integrated-7-2.preset`. An in-place R32
to R33 ALPM transaction removes that filename. A preview USB boot only
tests the newly built image, not this upgrade path.

New source-profile builds instead read the installed package's
`/usr/share/doc/linux-latte-integrated-7-2/kernel-release` receipt, which
changes with the package in the same transaction as the modules. The
preset uses the validated release string rather than a path: mkinitcpio
resolves the modules without copying a kernel to the ESP or replacing
the dedicated EFI signing hook. Missing or inconsistent provenance does
not fall back to the running kernel. Other package bases, including the
independent LPAT31, retain their existing presets.

For a previously built R32/R33 image using the exact stock assignment,
from the updated Flash Tools checkout run, **before** changing packages:

    python3 scripts/migrate_mipad2_source_preset.py --check
    sudo python3 scripts/migrate_mipad2_source_preset.py

The second command atomically replaces only the stock assignment, not
your default/fallback options, custom kernel paths or other presets.
It does not install a package, rebuild an initramfs or change the ESP,
firmware or GRUB. If an install has already lost its old kernel or uses
a customized assignment, the migration does not guess a replacement.
The existing boot-space and Secure Boot preflight still applies.

An isolated ALPM upgrade using the exact R32 and R33 packages above was
tested with Arch mkinitcpio 42.2. Its normal transaction hook rebuilt
both initramfs images for R33. Each contained the byte-identical R33
signed EROFS module and no R32 module paths. The separate ESP kernel
pathname was held as an unchanged sentinel; no physical firmware,
device storage or platform signing key was used.

## R34: isolated recovery candidate

R34 includes the RT5659 and TXN27520 ACPI companion guards from the
[immutable 7.2 source](https://github.com/E7G/linux_latte/tree/mipad2-7.2.15-rt5659-acpi-guard-20261202).
The producer requires the [full source build](https://github.com/E7G/linux_latte/actions/runs/46846158556)
and [independent UEFI fallback](https://github.com/E7G/linux_latte/actions/runs/46850975620)
proof of the same exact SHA before using that source. Use the existing
workflow with `kernel_profile=r34`; R32 remains the default and both
earlier profiles keep their replay provenance.

R34 uses `7.2.15-mipad2-integrated-r34`, separate preview artifacts with
`-r34` names, and a distinct inert kernel trial tar. Verification of
R34 requires the R34 producer's exact commit, upload, digest, release and
serial markers. An R33 receipt or tar cannot be relabeled as R34. Pass
`--profile r34` when checking an R34 trial archive with
`scripts/verify_mipad2_trial_bundle.py` and supply both trusted digests.

Neither a successful build nor a VM boot qualifies R34 on hardware.
Use an independent trial slot with verified GRUB readback and retain the
existing LPAT31 default and recovery. No automatic device deployment is
part of these workflows.
