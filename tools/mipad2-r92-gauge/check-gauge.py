"""Verify connected sysfs status against this same status read's gauge transactions."""
import argparse, json, re
from pathlib import Path
BASE="7.2.15-mipad2-integrated-lpat31"
TRIAL="7.2.15-mipad2-integrated-r92"

def check(log,release):
    def need(condition,msg):
        if not condition: raise ValueError(msg)
    need(release in (BASE,TRIAL),"unsupported release")
    h=re.findall(r"^release=(\S+) boot=([a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12})$",log,re.M)
    need(len(h)==1 and h[0][0]==release,"wrong kernel or boot ID")
    samples=re.findall(r"^sample=(\d+) status=(.+?) capacity=(\d+) online=1/1 usb=configured/configured$",log,re.M)
    need([i for i,_,_ in samples]==["1","2","3"],"expected three connected samples")
    counts=re.findall(r"entries-in-buffer/entries-written: (\d+)/(\d+)",log)
    need(len(counts)==1 and counts[0][0]==counts[0][1],"trace overflow")
    rows=log.splitlines()
    marks=[(i,m.group(1),m.group(2),m.group(3)) for i,row in enumerate(rows) if (m:=re.search(r"^\s*(\S+-\d+)\s+.*tracing_mark_write: sample_(\d+)_(start|end)$",row))]
    need([(i,t) for _,_,i,t in marks]==[(i,t) for i,_,_ in samples for t in ("start","end")],"marker order")
    result=[]
    for n,(i,status,soc) in enumerate(samples):
        start,task,*_=marks[n*2]; end,other,*_=marks[n*2+1]
        need(other==task,"read changed task")
        txn=[]; reg=None
        for line in rows[start+1:end]:
            parts=line.strip().split()
            need(parts and parts[0]==task,"unexpected task")
            w=re.search(r"i2c_write: i2c-0 #0 a=055 f=0000 l=1 \[([a-f0-9]{2})\]$",line)
            r=re.search(r"i2c_reply: i2c-0 #1 a=055 f=0001 l=2 \[([a-f0-9]{2})-([a-f0-9]{2})\]$",line)
            if w and reg is None:
                reg=int(w[1],16)
            elif r and reg is not None:
                txn.append((reg,int(r[2]+r[1],16))); reg=None
            else: raise ValueError("incomplete or ambiguous transfer")
        need(reg is None and [r for r,_ in txn[-2:]]==[0x14,0x0a],"missing final AverageCurrent / Flags reads")
        word,flags=txn[-2][1],txn[-1][1]
        ma=word if word<32768 else word-65536
        overlap=bool(flags&0x201==0x201 and ma<0)
        expected=("Discharging" if release==TRIAL and overlap else "Full" if flags&0x200 else "Charging" if ma>0 else "Discharging" if ma<0 else "Not charging")
        need(status.lower()==expected.lower(),f"unexpected status {status}, expected {expected}")
        need(0<=int(soc)<=100,"invalid SOC")
        result.append(dict(sample=int(i),capacity=int(soc),flags=f"0x{flags:04x}",current_mA=ma,status=status,overlap=overlap))
    return dict(release=release,boot=h[0][1],usb="configured",samples=result,overlap_count=sum(x["overlap"] for x in result))
if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__); p.add_argument("log",type=Path); p.add_argument("release",choices=[BASE,TRIAL]); a=p.parse_args()
    print(json.dumps(check(a.log.read_text(),a.release),indent=2))

