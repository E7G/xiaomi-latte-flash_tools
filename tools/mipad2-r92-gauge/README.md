# Mi Pad 2 7.2 / BQ27520 status-only lab
This tag rebuilds an isolated kernel package, not an installer or daily image.
Kernel source: E7G/linux_latte@48ef7933acd2a45f09ecb8949a33c60b5bba6a64.
The Arch SDK image digest, repository snapshot, package revision and source
commit are fixed in .github/workflows/build-dnx.yml. A fresh ephemeral module
signing key is generated per build; equivalent builds need not be byte-identical.
Run build-dnx.yml on this exact tag with the successful matching kernel UEFI
workflow run as uefi_run. The source CI/UEFI kernel and the Arch ALPM kernel
are separate builds: the latter still needs independent artifact verification,
boot, signature enforcement and a one-shot hardware check before promotion.

For the connected comparison, run capture-gauge.sh with bash as root on the
tablet before and after a candidate boot. It reads ordinary power-supply
attributes and briefly creates its own PID/device-filtered tracefs instance.
It does not write charger or battery registers, change charging policy, or
suspend. For each status read, use the final AverageCurrent (0x14) and Flags
(0x0a) transactions inside that sample's markers. Do not infer discharge
from charger online alone. FC + DSG + negative signed current is the overlap;
FC without DSG at positive current should remain Full. A connected control
alone does not prove the unplug transition. Preserve LPAT31 as saved entry.
