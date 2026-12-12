# 7.2 actual audio runtime application and remaining vendor DSP gap

[Pinned kernel source/evidence](https://github.com/E7G/linux_latte/blob/c0dec882c918703bcb01a647ef71b7d32d4b7077/fix_file/MIPAD2_AUDIO_RUNTIME_7_2.md).

Installed UCM8 files were correct but actual live speaker selectors were Left/Left.
With no clients/PCM, temporary sink mute + WirePlumber-only reload applied Left/Right;
exact normal volume/mute/default device/profile restored. ALSA selectors retained
across one12s s2idle/S0I3 return (11.602976s PMC increment), with no kernel errors.
This is control-level retention, not independent on-wire or acoustic verification.

One6s digital-zero source flowed through normal PipeWire playback: RUNNING observed,
exit0, no new kernel/xrun markers, channel selectors and volume/mute unchanged.
Original3s-after-EOF idle gate failed and is retained; later SAME playback was closed
and nodeSUSPENDED. Configured idle default5s made3s premature, but exact close latency
was not measured, no repeat playback or retroactive full-pass claim.

Actual kernel binds both amps to built-in tfa989x, which bypasses CoolFlux DSP.
Present tfa98xx.cnt and unselected tfa98xx-xiaomi source do not prove vendor firmware
execution/calibration/protection/profile equivalence. Proper vendor DSP integration
is still required for OEM parity; no module hot switch or firmware write was done.
No nonzero tone or microphone capture; human listening remains unverified.

Also fixed a real host-oracle integrity defect:9Python assert checks disappeared
under-O. The historical optimized wrong-channel false positive was reproduced;
explicit requirements now reject wrong-channel/compiler-failure controls in both
modes, while32layout scenarios across two actual ALSA libraries pass. Host fixtures
remain synthetic controls, not additional hardware/DSP acceptance.

No kernel C/build/reboot, UCM profile/package input changes or automatic audio-service
restart hook.686 protected files/35aliases and user lock preferences unchanged;
raw mixer/PipeWire/kernel/pointer traces remain tablet-private. Prior camera/hang/DMA,
S5/full-image and actual vendor-quality audio requirements stay open.

## LPAT31 digital zero and runtime idle

Run only as the logged-in tablet user, with no audio clients, no headset,
and the normal PipeWire speaker sink selected at or below 10%. The check
requires Python 3.10+, amixer, pactl, pw-cat, debugfs and an existing
non-interactive sudo permission for reading DAPM widget headers with head.
It does not edit controls, restart services or record audio. It starts a
six-second stereo stream of digital zeros through the actual speaker path.

```sh
python3 -IB scripts/mipad2_audio_idle.py
```

On the USB-connected 7.2.15 LPAT31 tablet with UCM already running, the
player ran for 6.235 s. During playback PCM0 was RUNNING, the platform
clock, PLL, AIF2TX and both AMPE/POWER paths were on. Left AIFINL and
Right AIFINR were on, and neither opposite input nor Headphone was on.
At player exit PCM0 was still running. The first sample showing closed PCM
and all observed widgets off spanned +5.032 to +5.143 s. The first sample
also showing 808622A8:00 runtime-suspended spanned +7.621 to +7.702 s;
the idle recheck passed. Default sink, volume, mute and selectors matched.

These are polling windows relative to observed process exit, not exact
transition times or measured watts. The script allows 15 s for runtime
idle on this stack. This is a separate LPAT31 result, not a reclassification
of the earlier three-second failure. It proves neither pre-UCM routing,
physical stereo separation, nor factory DSP operation. No microphone,
headset or nonzero test signal is involved.

Host-only negative controls (no tablet required):

```sh
python3 -OB tests/test_mipad2_audio_idle.py
```
