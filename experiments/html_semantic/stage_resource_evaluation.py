#!/usr/bin/env python3
"""Reproducible stage executor stress test, aggregate metrics and peak RSS."""
import argparse
from collections import defaultdict
import hashlib
import json
from pathlib import Path
import platform
import random
import re
import statistics
import subprocess


def cohort(manifest,mixed):
    rng=random.Random(20261205)
    rows=[r for r in json.loads(manifest.read_text()) if r.get("partition")=="dev"]
    groups=defaultdict(list)
    for row in rows:
        path=manifest.resolve().parent/row["path"]
        size=path.stat().st_size
        bucket="<64KiB" if size<65536 else "<1MiB" if size<1048576 else ">=1MiB"
        groups[bucket].append(path)
    result=[]
    for _,paths in sorted(groups.items()):
        rng.shuffle(paths)
        result.extend(paths[:20])
    authored=[mixed.resolve().parent/r["path"] for r in json.loads(mixed.read_text())
              if r.get("partition")=="dev"]
    result.extend(authored)
    rng.shuffle(result)
    if not result:
        raise ValueError("empty development cohort")
    return result


def run(binary,mode,workers,docs,paths):
    mac=platform.system()=="Darwin"
    result=subprocess.run(["/usr/bin/time","-l" if mac else "-v",str(binary),mode,
                           str(workers),str(docs),*map(str,paths)],
                           capture_output=True,text=True,check=True,timeout=1200)
    row=json.loads(result.stdout)
    pattern=r"^\s*(\d+)\s+maximum resident set size" if mac else r"^\s*Maximum resident set size \(kbytes\):\s*(\d+)"
    match=re.search(pattern,result.stderr,re.MULTILINE)
    if not match:
        raise ValueError("missing process RSS")
    row["rss_bytes"]=int(match[1])*(1 if mac else 1024)
    if row["attempts"]!=workers*docs or row["deterministic_attempts"]!=row["attempts"]:
        raise ValueError("missing verified attempts")
    return row


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("manifest",type=Path)
    p.add_argument("mixed",type=Path)
    p.add_argument("binary",type=Path)
    p.add_argument("--documents-per-worker",type=int,default=500)
    p.add_argument("--repetitions",type=int,default=3)
    a=p.parse_args()
    if not 1<=a.documents_per_worker<=100000 or not 2<=a.repetitions<=10:
        p.error("invalid benchmark bounds")
    paths=cohort(a.manifest,a.mixed)
    # Hash only bounded observations, not absolute paths. Aggregate order
    # identity is replayable without publishing private source paths.
    digest=hashlib.sha256()
    for path in paths:
        with path.open("rb") as f:
            digest.update(hashlib.sha256(f.read(1048577)).digest())
    print(json.dumps({"cohort":len(paths),"ordered_input_sha256":digest.hexdigest(),
                      "manifest_sha256":hashlib.sha256(a.manifest.read_bytes()).hexdigest(),
                      "mixed_manifest_sha256":hashlib.sha256(a.mixed.read_bytes()).hexdigest()}))
    results=defaultdict(list)
    for workers in (1,4):
        for repeat in range(a.repetitions):
            for mode in (("legacy","semantic") if repeat%2==0 else ("semantic","legacy")):
                row=run(a.binary.resolve(),mode,workers,a.documents_per_worker,paths)
                row["repeat"]=repeat
                results[(workers,mode)].append(row)
                print(json.dumps(row),flush=True)
    for (workers,mode),rows in sorted(results.items()):
        metrics={k:statistics.median(r[k] for r in rows) for k in
                 ("p50_ns","p95_ns","wall_ns","gc_bytes","gc_cycles","gc_pause_ns","rss_bytes")}
        print(json.dumps({"summary":True,"workers":workers,"mode":mode,
                          "trials":len(rows),**metrics}))

if __name__=="__main__":
    main()
