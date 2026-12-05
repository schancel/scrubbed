#!/usr/bin/env python3
"""macOS per-page process wall time and maximum RSS (includes startup)."""
import argparse
import json
from pathlib import Path
import re
import statistics
import subprocess
import time
def main():
    p=argparse.ArgumentParser()
    p.add_argument("manifest",type=Path)
    p.add_argument("--split",choices=["dev","heldout"],required=True)
    p.add_argument("--command",nargs=argparse.REMAINDER,required=True)
    a=p.parse_args()
    root=a.manifest.resolve().parent
    times=[];rss=[]
    for c in json.loads(a.manifest.read_text()):
        if c["split"]!=a.split:continue
        start=time.monotonic()
        r=subprocess.run(["/usr/bin/time","-l",*a.command,str(root/c["path"])],
                         stdout=subprocess.DEVNULL,stderr=subprocess.PIPE,
                         text=True,timeout=120,check=True)
        times.append((time.monotonic()-start)*1000)
        m=re.search(r"(\d+)\s+maximum resident set size",r.stderr)
        if m:rss.append(int(m.group(1)))
    print(json.dumps({"pages":len(times),"p50_ms":statistics.median(times),
                      "p95_ms":sorted(times)[max(0,int(.95*len(times)+.999)-1)],
                      "max_rss_bytes":max(rss,default=None)}))
if __name__=="__main__":main()
