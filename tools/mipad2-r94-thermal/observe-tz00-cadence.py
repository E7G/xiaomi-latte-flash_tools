#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Observe kernel thermal samples without asking the kernel to sample the zone."""
from argparse import ArgumentParser
from pathlib import Path
import json
import socket
import struct
import subprocess
import time

NL = struct.Struct("=IHHII")
GA = struct.Struct("=BBH")
AT = struct.Struct("=HH")
def require(ok, message):
    if not ok:
        raise ValueError(message)
def entries(buf, hdr, kind):
    off = 0
    while off < len(buf):
        require(len(buf)-off >= hdr.size, "truncated netlink header")
        h = hdr.unpack_from(buf, off)
        n = h[0]
        require(hdr.size <= n <= len(buf)-off, "invalid netlink record length")
        yield h, buf[off+hdr.size:off+n]
        off += (n+3)&~3
    require(off == len(buf), f"invalid {kind} alignment")
def attrs(buf):
    result = {}
    for (_, kind), val in entries(buf, AT, "attribute"):
        typ = kind & 0x3fff
        require(typ not in result, "duplicate netlink attribute")
        result[typ] = val
    return result
def thermal_sample(family, buf):
    for (_, kind, _, seq, pid), body in entries(buf, NL, "message"):
        require(kind == family and seq == pid == 0, "unexpected multicast header")
        require(len(body)>=GA.size and GA.unpack_from(body) == (0, 2, 0), "not a thermal-v2 sample")
        a = attrs(body[GA.size:])
        require(2 in a and 3 in a and len(a[2]) == len(a[3]) == 4, "invalid sample payload")
        yield struct.unpack("=I", a[2])[0], struct.unpack("=i", a[3])[0]
def tx(s, timeout):
    s.settimeout(timeout)
    data, _, flags, peer = s.recvmsg(1<<16)
    require(peer[0] == 0 and not flags & socket.MSG_TRUNC, "non-kernel or truncated netlink packet")
    return data
def resolve(s):
    data = GA.pack(3, 2, 0) + AT.pack(12, 2) + b"thermal\0"
    s.sendto(NL.pack(NL.size+len(data), 16, 1, 19, 0)+data, (0,0))
    msgs = list(entries(tx(s, 2.0), NL, "controller"))
    require(len(msgs) == 1, "ambiguous family reply")
    (_, typ, _, seq, _), b=msgs[0]
    require(typ == 16 and seq == 19 and len(b)>=GA.size and b[0] == 1, "bad family reply")
    a=attrs(b[GA.size:])
    require(a[2]==b"thermal\0" and struct.unpack("=I", a[3])[0]==2, "thermal family version differs")
    g=[]
    for val in attrs(a[7]).values():
        inner=attrs(val)
        if inner[1] == b"sampling\0":
            g.append(struct.unpack("=I", inner[2])[0])
    require(len(g)==1 and g[0]>0, "no unique thermal sampling group")
    return struct.unpack("=H", a[1])[0],g[0]
def read(p):
    return Path(p).read_text().strip()
def guard(boot, release):
    require(read("/proc/sys/kernel/random/boot_id")==boot, "boot changed")
    require(subprocess.check_output(["uname","-r"],text=True).strip()==release,"unexpected kernel")
    require(read("/sys/class/dmi/id/sys_vendor")=="Xiaomi Inc" and
            read("/sys/class/dmi/id/product_name")=="Mipad2","board mismatch")
    require(read("/sys/class/udc/dwc3.0.auto/state")=="configured","configured USB lost")
def cadence(rows, lo, hi):
    require(len(rows)>=4, "missing periodic samples")
    require(all(min(lo,hi)-1200 <= t <= max(lo,hi)+1200 for _,t in rows), "samples differ from SYSTEMP2")
    gaps=[(b[0]-a[0])/1000 for a,b in zip(rows,rows[1:])]
    require(all(1450 <= n <= 3500 for n in gaps), "not an approximately two-second cadence")
    return gaps
def main():
    ap=ArgumentParser(description=__doc__)
    ap.add_argument("release")
    ap.add_argument("--require-cadence",action="store_true")
    arg=ap.parse_args()
    boot=read("/proc/sys/kernel/random/boot_id")
    guard(boot,arg.release)
    z=list(Path("/sys/class/thermal").glob("thermal_zone[0-9]*"))
    zz=[p for p in z if read(p/"type")=="acpitz" and (p/"device/path").is_file() and
        read(p/"device/path")==r"\_TZ_.TZ00"]
    peer=[p for p in z if read(p/"type")=="chtwc-sys2"]
    require(len(zz)==len(peer)==1,"thermal zone identity differs")
    zone_id=int(zz[0].name.removeprefix("thermal_zone"))
    lo=int(read(peer[0]/"temp"))
    require(10000<=lo<=50000,"not an indoor awake sample")
    seen,rows={},[]
    with socket.socket(socket.AF_NETLINK,socket.SOCK_RAW,16) as s:
        s.bind((0,0))
        family,group=resolve(s)
        s.setsockopt(270,1,group) # SOL_NETLINK, NETLINK_ADD_MEMBERSHIP
        t0=time.monotonic_ns()
        until=t0+13_000_000_000
        while (left:=until-time.monotonic_ns())>0:
            try:
                data=tx(s,left/1e9)
            except socket.timeout:
                break
            now=time.monotonic_ns()
            for zid,val in thermal_sample(family,data):
                seen[zid]=seen.get(zid,0)+1
                if zid == zone_id:
                    rows.append(((now-t0)//1000,val))
    hi=int(read(peer[0]/"temp"))
    require(10000<=hi<=50000,"not an indoor awake sample")
    guard(boot,arg.release)
    gaps=cadence(rows,lo,hi) if arg.require_cadence else []
    print(json.dumps(dict(boot=boot,release=arg.release,zone_id=zone_id,window_s=13,seen=seen,
                          tz00_mono_us_mC=rows,peer_mC=[lo,hi],gaps_ms=gaps,checked_cadence=arg.require_cadence)))
if __name__=="__main__":
    main()
