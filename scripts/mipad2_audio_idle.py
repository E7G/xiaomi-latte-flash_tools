#!/usr/bin/env python3
"""Mi Pad 2 LPAT31: silent speaker path and runtime idle smoke test."""
import json
import os
from pathlib import Path
import re
import subprocess as sp
import time

SINK = "alsa_output.platform-cht-bsw-rt5659.HiFi__Speaker__sink"
CARD = Path("/proc/asound/card0")
ROOT = Path("/sys/kernel/debug/asoc/cht-bsw-rt5659")
POWER = Path("/sys/bus/platform/devices/808622A8:00/power/runtime_status")
NODES = ["dapm/Platform Clock", "dapm/Ext Spk", "i2c-10EC5659:01/dapm/PLL",
         "i2c-10EC5659:01/dapm/AIF2TX"]
for num, side, channel in [(0, "Left", "L"), (1, "Right", "R")]:
    NODES.extend(f"i2c-tfa9890:0{num}/dapm/{side} {node}"
                 for node in ("POWER", "AMPE", "AIFIN" + channel))

# Observe, but never enable, the opposite channel or headphone path.
UNUSED = ["i2c-tfa9890:00/dapm/Left AIFINR",
          "i2c-tfa9890:01/dapm/Right AIFINL", "dapm/Headphone"]


def require(cond, why):
    if not cond:
        raise RuntimeError(why)


def read(*args):
    return sp.check_output(args, text=True, timeout=4).strip()


def selectors():
    for name, val in [("Left Amp Input", "0"), ("Right Amp Input", "1"),
                      ("Headphone Jack", "off"), ("Headset Mic Jack", "off")]:
        iface = "CARD" if name.endswith(" Jack") else "MIXER"
        out = read("amixer", "-c", "0", "cget", f"iface={iface},name='{name}'")
        require(out.endswith(": values=" + val), name)


def desktop():
    require(not read("pactl", "list", "short", "sink-inputs") and
            not read("pactl", "list", "short", "source-outputs"), "client busy")
    require(read("pactl", "get-default-sink") == SINK, "wrong speaker sink")
    require(any(row.split()[1] == SINK and row.endswith("SUSPENDED")
                for row in read("pactl", "list", "short", "sinks").splitlines()),
            "speaker not suspended")
    selectors()
    vol = read("pactl", "get-sink-volume", SINK)
    levels = re.findall(r": (\d+) /", vol)
    require(len(levels) == 2 and max(map(int, levels)) <= 6554, "volume >10% or unknown")
    return vol, read("pactl", "get-sink-mute", SINK)


def sample():
    pcm = {}
    for name in ("pcm0p", "pcm0c", "pcm1p"):
        head = (CARD / name / "sub0/status").read_text().splitlines()[0]
        pcm[name] = head.removeprefix("state: ").strip()
    require(pcm["pcm0c"] == pcm["pcm1p"] == "closed", "other PCM busy")
    paths = NODES + UNUSED
    data = read("sudo", "-n", "head", "-q", "-n", "1", *(ROOT / n for n in paths))
    on = []
    lines = data.splitlines()
    require(len(lines) == len(paths), "missing DAPM widget")
    for path, line in zip(paths, lines):
        label = Path(path).name
        key, value = line.split(": ", 1)
        state = value.split()[0]
        require(key == label and state in ("On", "Off"), "unexpected DAPM format")
        if state == "On":
            require(path not in UNUSED, "unexpected active path: " + key)
            on.append(key)
    return pcm["pcm0p"], on, POWER.read_text().strip()


IDLE = ("closed", [], "suspended")
ACTIVE = ("RUNNING", [Path(n).name for n in NODES], "active")


def main():
    os.environ["LC_ALL"] = "C"
    require(os.getuid() != 0, "run as logged-in desktop user")
    require(os.uname().release.startswith("7.2.") and
            Path("/sys/class/dmi/id/sys_vendor").read_text().strip() == "Xiaomi Inc" and
            Path("/sys/class/dmi/id/product_name").read_text().strip() == "Mipad2" and
            (CARD / "id").read_text().strip() == "chtbswrt5659", "wrong target")
    before = desktop()
    require(sample() == IDLE, "not idle")
    print(os.uname().release, "idle, selectors 0/1", flush=True)
    with os.fdopen(os.memfd_create("digital-zero"), "w+b") as zeros:
        zeros.truncate(288000 * 2 * 2)
        player = sp.Popen(["pw-cat", "--playback", "--raw", "--rate", "48000",
                           "--channels", "2", "--format", "s16", "--target", SINK,
                           "-"], stdin=zeros)
        start = time.monotonic()
        try:
            time.sleep(1.5)
            playing = sample()
            print("during", json.dumps(playing), flush=True)
            selectors()
            require(player.poll() is None, "early player exit")
            require(player.wait(timeout=8) == 0, "playback failed")
        finally:
            if player.poll() is None:
                player.kill()
                player.wait()
    end = time.monotonic()
    print("player seconds", round(end - start, 3), flush=True)
    last = None
    until = end + 15
    state = None
    while time.monotonic() < until:
        t0 = time.monotonic()
        state = sample()
        t1 = time.monotonic()
        if state != last or state == IDLE:
            print("after exit", round(t0-end, 3), round(t1-end, 3),
                  json.dumps(state), flush=True)
        if state == IDLE:
            break
        last = state
        time.sleep(0.2)
    require(state == IDLE and t1 <= until, "idle timeout")
    time.sleep(0.5)
    require(sample() == IDLE, "not stable at recheck")
    require(desktop() == before, "volume or mute changed")
    require(5.5 <= end - start <= 9, "unexpected player duration")
    require(playing == ACTIVE, "incomplete active path")
    print("PASS: digital-zero path, not acoustic output or DSP calibration")


if __name__ == "__main__":
    main()
