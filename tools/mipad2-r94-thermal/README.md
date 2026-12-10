# Mi Pad 2 7.2.15 R94 automatic TZ00 sampling experiment

Kernel-only and not a daily kernel or installer. This prototype uses the
existing thermal-core polling path only on the affected firmware zone when
its native period is absent and the ACPI result falls back to the calibrated
SYSTEMP2 source. Neither the threshold nor the voltage/charge policy changes.

- The recipe requires a full source and independent UEFI run for the immutable
  linux_latte prototype tag, then builds in a pinned Arch SDK.
- The adjacent compare script measures TZ00 against calibrated SYSTEMP2. The
  netlink observer separately requires an approximately two-second stream
  of kernel-generated TZ00 events without calling get_temp on TZ00.
  It can first be used against LPAT31 without --require-cadence as a
  negative control. Use python3 -B observe-tz00-cadence.py with the exact
  uname release and --require-cadence for the R94 case.
- Offline kit: provide the authenticated package digest, the [LPAT31 release
  fixture](https://github.com/E7G/linux_latte/releases/tag/mipad2-7.2.15-lpat31-cloud-fallback-20261209),
  and the signed exact-version Arch SDK packages listed in prepare-sdk.sh.
  Run:

```sh
bash replay.sh /path/to/kernel-artifact.json "$ALPM_SHA256" \
  /path/to/lpat31 /path/to/pkg-cache /path/to/extra-cache /path/to/new-output
```

Offline scope is exact build boot, 11 signed modules loaded, all 37 CMS
signatures verified, negative controls, and Btrfs one-shot + LPAT31 fallback.
It does not establish a cadence, critical shutdown, sleep, or power draw.
The physical observer does not generate heat, write thermal settings or use
PMIC debug registers. No normal-temperature result validates critical shutdown.
