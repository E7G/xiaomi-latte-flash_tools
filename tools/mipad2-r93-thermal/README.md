# Mi Pad 2 7.2.15 R93 TZ00 lab

This immutable tag builds a side-by-side kernel only. It is not an installer
or a daily image and does not change any boot default. The pinned source is
[E7G/linux_latte#122](https://github.com/E7G/linux_latte/pull/122); the signed
source CI result and an independent matching UEFI result are required before
the pinned Arch SDK produces the ALPM. A separate exact-package UEFI,
signatures and Btrfs rollback test are required before a real boot.

The adjacent `compare-tz00.sh` is a read-only connected control. It checks the
identified TZ00 zone's unmodified 90 °C critical trip, a live thermal-guard
service, availability of unaffected sensors, and agreement of TZ00 with
the calibrated SYSTEMP2 reading on the candidate. It does not program
thresholds, change polling, generate heat or claim a critical shutdown test.
On LPAT31 the same comparison requires the reproduced 0 °C fallback.

