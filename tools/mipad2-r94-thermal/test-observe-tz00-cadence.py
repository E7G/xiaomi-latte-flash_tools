#!/usr/bin/env python3
"""Qualification negative controls, no netlink socket or hardware access."""
import runpy
import struct
import unittest
from pathlib import Path
p=Path(__file__).resolve().parent
m=runpy.run_path(str(p/"observe-tz00-cadence.py"))
packet, cadence=m["thermal_sample"],m["cadence"]
NL, GA, AT=map(m.get,("NL","GA","AT"))
def sample(kind=31, rev=2, pid=0, idx=0, temp=-1700, dup=b""):
    body=GA.pack(0,rev,0)+AT.pack(8,2)+struct.pack("=I",idx)+AT.pack(8,3)+struct.pack("=i",temp)+dup
    return NL.pack(NL.size+len(body),kind,0,0,pid)+body
class Observer(unittest.TestCase):
    def test_signed_temperature_and_two_records(self):
        self.assertEqual(list(packet(31,sample()+sample(idx=2,temp=28000))),[(0,-1700),(2,28000)])
    def test_wrong_family(self):
        with self.assertRaises(ValueError):list(packet(31,sample(kind=34)))
    def test_wrong_version(self):
        with self.assertRaises(ValueError):list(packet(31,sample(rev=1)))
    def test_user_origin(self):
        with self.assertRaises(ValueError):list(packet(31,sample(pid=27000)))
    def test_truncation(self):
        with self.assertRaises(ValueError):list(packet(31,sample()[:-1]))
    def test_duplicate_temp(self):
        with self.assertRaises(ValueError):list(packet(31,sample(dup=AT.pack(8,3)+bytes(4))))
    def test_pass(self):
        self.assertEqual(cadence([(i*2_000_000,28000) for i in range(5)],27800,27900),[2000]*4)
    def test_too_few(self):
        with self.assertRaises(ValueError):cadence([(i*2_000_000,28000) for i in range(3)],27800,27900)
    def test_overflow_or_bursted(self):
        with self.assertRaises(ValueError):cadence([(i,28000) for i in range(5)],27800,27900)
    def test_fake_zero(self):
        with self.assertRaises(ValueError):cadence([(i*2_000_000,0) for i in range(5)],27800,27900)
if __name__=="__main__":
    unittest.main()