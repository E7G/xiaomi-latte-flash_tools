# Recover the R36 rootfs package inputs (2026-12-02 UTC)

The lock records all 696 installed package/version pairs from the
[hardware-qualified R36 preview producer](https://github.com/E7G/xiaomi-latte-flash_tools/actions/runs/46927523405).
It does not contain or replace the original package signing keys or the
installed tablet's files. [Use the regular workflow](../../docs/MIPAD2-72-REPLAY.md)
to build a new image with the pinned kernel source.

To audit the historical inputs without pacman state, root access or a tablet:

```bash
mkdir -p indexes
for repo in core extra; do
  curl --fail --show-error --location "https://archive.archlinux.org/repos/2026/12/02/$repo/os/x86_64/$repo.db" -o "indexes/$repo.db"
done
curl --fail --show-error --location "https://archive.repo.archlinuxcn.org/repos/2026/12/02/x86_64/archlinuxcn.db" -o indexes/archlinuxcn.db
python3 scripts/verify_r36_rootfs_replay.py indexes --manifest > r36-package-inputs.json
```

The command verifies the three index hashes and the original 696-line receipt.
Its manifest includes the equivalent download URLs, byte lengths and SHA-256
digests for 695 non-kernel inputs. GNOME Shell 51.2 is a signed single-package
override from the official Arch archive; the separately built kernel is identified
by its source commit and the historical ALPM digest. A future source build can
have a different digest because it generates a fresh module signing key.

Use `--package-cache DIR` to also check the actual 695 package files. Name each
cached file by its SHA-256 (not the repository filename). This checks bytes
only, not OpenPGP signatures. Supply original detached signatures and use the
normal trusted pacman keyrings when preparing packages for installation; do
not bypass the Arch or Arch Linux CN trust policy.
[Historical scope and signature evidence](https://github.com/E7G/xiaomi-latte-flash_tools/pull/52#issuecomment-7353137035).
This does not assert a bit-identical full rootfs build or modify the standard
rolling image workflow.
