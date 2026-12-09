#!/usr/bin/env python3
"""Saved RTC and trace fixture controls for the post-wait timing audit."""
import importlib.util
import hashlib
import json
from pathlib import Path
import tempfile
import unittest


def load(name, alias):
    file=Path(__file__).with_name(name)
    spec=importlib.util.spec_from_file_location(alias,file)
    m=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


a=load("audit-r91-return.py","audit")
f=load("test-parse-r91-snapshot.py","trace_fixture")
BOOT="1d765706-6363-48d1-bc15-46bb9628f717"
K="0"*64

def fixture(p, *, pme_stable=True, sample="00000003"):
    before=a.WRAP_US-32
    trace=f.fmt(f.STAGES).replace("s0i3_tmr=0x00012345",f"s0i3_tmr=0x{sample}")
    pme="32:CPU0,CPU1:2,1"
    rtc=("\n".join(["INFO PMC sample window: 12000000us (per-counter limit 13300000us)",
          f"INFO S0I3 delta:  192us (modulo counter period) (before {before}us, after 160us)",
          "INFO S0 delta:  128us (before 4622976us, after 4623104us)",
          "INFO wake IRQ: 9; RTC fixed-event count: 7 -> 8",
          "INFO RTC clock at resume: 113; armed RTC epoch: 112",
          f"INFO virtual PME child IRQ snapshot: {pme} -> "+(pme if pme_stable else "32:CPU0,CPU1:3,1")])+"\n")
    ident=dict(boot_id=BOOT,kernel_sha256=K,release=a.RELEASE,arm="post",case=1,boottime_ns=42)
    req=dict(ident,phase="requested")
    row=dict(case=1,kernelrelease=a.RELEASE,source_commit=a.SOURCE,raw_unqualified=True,suspend_exit=1)
    raw=json.dumps(dict(report=row,case_log=rtc,trace_log=trace)).encode()
    ret=dict(ident,phase="returned",boottime_ns=43,exit_code=1,receipt_sha256=hashlib.sha256(raw).hexdigest())
    (p/"01-requested.json").write_text(json.dumps(req))
    (p/"01-returned.json").write_text(json.dumps(ret))
    (p/"01-receipt.bin").write_bytes(raw)

class Audit(unittest.TestCase):
    def test_rtc_and_counter_wrap(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)
            fixture(p)
            v=a.inspect(p,BOOT,K)
            self.assertTrue(v["rtc_corroborated"])
            self.assertEqual(v["s0i3"]["before_to_trace_us"],128)
            self.assertEqual(v["s0i3"]["trace_to_after_us"],64)

    def test_pme_change_is_not_rtc_proven(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)
            fixture(p,pme_stable=False)
            self.assertFalse(a.inspect(p,BOOT,K)["rtc_corroborated"])

    def test_trace_outside_counter_arc_is_rejected(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)
            fixture(p,sample="00000006")
            with self.assertRaisesRegex(ValueError,"outside"):
                a.inspect(p,BOOT,K)

    def test_detect_rebound_bytes_and_boot(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)
            fixture(p)
            with self.assertRaisesRegex(ValueError,"unexpected witness identity"):
                a.inspect(p,"0"*8+"-0000-0000-0000-"+"0"*12,K)
            (p/"01-receipt.bin").write_bytes((p/"01-receipt.bin").read_bytes()+b"\n")
            with self.assertRaisesRegex(ValueError,"raw receipt changed"):
                a.inspect(p,BOOT,K)

if __name__=="__main__":
    unittest.main(verbosity=2)
