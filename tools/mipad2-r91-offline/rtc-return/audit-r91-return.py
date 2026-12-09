#!/usr/bin/env python3
"""Offline cross-check of raw R91 post-wait PMC timers, not a resume policy."""
import argparse
import hashlib
from importlib.util import module_from_spec, spec_from_file_location
import json
from pathlib import Path
import re
import uuid

SOURCE = "5cabf350ffed1a1b746a6d1b6058fd15d85acfa0"
RELEASE = "7.2.15-mipad2-integrated-r91"
SHIFT = 5  # Pinned kernel include/linux/platform_data/x86/pmc_atom.h.
TICK = 1 << SHIFT
WRAP_US = (1 << 32) * TICK


def require(ok, why):
    if not ok:
        raise ValueError(why)


def unique(regex, text):
    values = re.findall(regex, text, re.M)
    require(len(values) == 1, f"missing or repeated RTC output: {regex}")
    return values[0]


def timer(log, state, raw, cap):
    require(type(raw) is int and 0 <= raw < 1 << 32, "invalid raw timer")
    delta, wrap, before, after = unique(
        rf"^INFO {state} delta:  (\d+)us( \(modulo counter period\))? \(before (\d+)us, after (\d+)us\)$",
        log)
    delta, before, after = map(int, (delta, before, after))
    require(all(0 <= n < WRAP_US and n % TICK == 0 for n in (delta, before, after)), "non-tick counter data")
    require(bool(wrap) == (before > after) and (after-before) % WRAP_US == delta <= cap,
            "invalid modular delta or sample-window limit")
    at_trace = raw * TICK
    before_to_trace = (at_trace - before) % WRAP_US
    require(before_to_trace <= delta, f"{state} trace lies outside the clock interval")
    return dict(before_us=before, after_us=after, at_trace_us=at_trace, before_to_trace_us=before_to_trace,
                trace_to_after_us=delta-before_to_trace, reported_us=delta)


def inspect(path, boot, kernel):
    require(str(uuid.UUID(boot)) == boot and re.fullmatch(r"[a-f0-9]{64}", kernel), "invalid known identity")
    req, ret = (json.loads((path / f"01-{p}.json").read_bytes()) for p in ("requested","returned"))
    for phase, row in (("requested", req), ("returned", ret)):
        require((row["boot_id"],row["release"],row["kernel_sha256"],row["arm"],row["case"],row["phase"]) ==
                (boot,RELEASE,kernel,"post",1,phase),"unexpected witness identity")
        require(type(row["boottime_ns"]) is int and row["boottime_ns"]>0,"invalid boot clock")
    require(ret["boottime_ns"]>=req["boottime_ns"],"witness clock regressed")
    raw=(path / "01-receipt.bin").read_bytes()
    require(0<len(raw)<=524288 and hashlib.sha256(raw).hexdigest()==ret["receipt_sha256"],"raw receipt changed")
    packet=json.loads(raw)
    row=packet["report"]
    require(row == dict(case=1, kernelrelease=RELEASE, source_commit=SOURCE, raw_unqualified=True,
                        suspend_exit=ret["exit_code"]),"wrong raw report")
    spec=spec_from_file_location("r91_parse",Path(__file__).with_name("parse-r91-snapshot.py"))
    parser=module_from_spec(spec)
    spec.loader.exec_module(parser)
    trace=parser.parse(packet["trace_log"],entry_armed=False)
    log=packet["case_log"]
    elapsed,cap=map(int, unique(r"^INFO PMC sample window: (\d+)us \(per-counter limit (\d+)us\)$",log))
    require(0<elapsed<=cap<WRAP_US and cap == elapsed+elapsed//10+100000,"bad PMC time window")
    s0i3=timer(log,"S0I3",trace["state"]["s0i3_tmr"],cap)
    s0=timer(log,"S0",trace["state"]["s0_tmr"],cap)
    irq,before,after=map(int, unique(r"^INFO wake IRQ: (\d+); RTC fixed-event count: (\d+) -> (\d+)$",log))
    now,alarm=map(int, unique(r"^INFO RTC clock at resume: (\d+); armed RTC epoch: (\d+)$",log))
    pme_before,pme_after=unique(r"^INFO virtual PME child IRQ snapshot: (\S+) -> (\S+)$",log)
    rtc_proven=(irq==9 and before+1==after and 0<=now-alarm<=2 and pme_before==pme_after!="unavailable" and
                not any(x in log for x in ("without corroborating evidence","different wake source","PME child interrupt evidence changed")))
    return dict(rtc_corroborated=rtc_proven, kernelrelease=RELEASE, source_commit=SOURCE, kernel_sha256=kernel,
                boot_id=boot, case=1, s0i3=s0i3, s0=s0, trace=trace, raw_receipt_sha256=ret["receipt_sha256"],
                d3_pss_scope="post-wait only; not a measurement inside residency or evidence of causation",
                suspend_exit=ret["exit_code"])


if __name__=="__main__":
    a=argparse.ArgumentParser(description=__doc__)
    a.add_argument("evidence",type=Path)
    a.add_argument("expected_boot")
    a.add_argument("expected_kernel_sha256")
    args=a.parse_args()
    print(json.dumps(inspect(args.evidence,args.expected_boot,args.expected_kernel_sha256),sort_keys=True,indent=2))
