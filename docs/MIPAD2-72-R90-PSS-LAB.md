# Isolated Mi Pad 2 7.2 R90 PSS experiment

This historical lab recipe lives on the `mipad2-72-r90-pss-lab-20261203` tag
only. It is not an image profile, a distribution update, or a default kernel.
The tagged workflow builds only the ALPM; it does not build an installer,
sign an EFI boot chain, install a package, or access a physical device.

```sh
gh workflow run build-dnx.yml -R E7G/xiaomi-latte-flash_tools \
  --ref mipad2-72-r90-pss-lab-20261203
```

The candidate source is `98727922251d8fe8c25a549e7f85b373f9d9efb3` in
[E7G/linux_latte#116](https://github.com/E7G/linux_latte/pull/116). The input
kernel config and code have an independent signed and UEFI-tested
`-release-ci` build. That build's kernel and modules are **not** the
`-r90` bytes. The isolated ALPM requires its own checks before any hardware
trial. Never run `pacman -U` against the tablet for this artifact: the package
uses the existing 7.2 ALPM package base. Use only verified files in an
independent trial slot with the LPAT31 saved boot entry unchanged.
