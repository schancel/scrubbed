#!/usr/bin/env python3
"""Interleaved in-process timing and determinism audit of two exact probe builds.

Pass timed_probe and corpus_probe builds for each version. No private text or
paths appear in reports. Timing excludes input read, process launch and JSON
serialization; RSS is separately measured by measure_probe_resources.py.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
import math
from pathlib import Path
import statistics
from compare_corpus import probe

def groups(size):
    return ("all", "<64KiB" if size<65536 else "<1MiB" if size<1048576 else ">=1MiB")

def audit(cases,root,tools,repetitions):
    totals=defaultdict(list); outcomes=defaultdict(Counter); signatures={}
    for repeat in range(repetitions):
        for start in range(0,len(cases),32):
            batch=cases[start:start+32]
            paths=[root/c["path"] for c in batch]
            for name,timed,content in (tools if (repeat+start//32)%2==0 else tools[::-1]):
                times,_=probe([str(timed)],paths)
                outputs,_=probe([str(content)],paths)
                for idx,(path,t,row) in enumerate(zip(paths,times,outputs),start):
                    # Canonical serialized output, not just length or token set.
                    digest=hashlib.sha256(json.dumps(row,sort_keys=True,ensure_ascii=False).encode()).digest()
                    key=(name,idx)
                    if repeat==0: signatures[key]=digest
                    same=signatures[key]==digest
                    for group in groups(path.stat().st_size):
                        totals[(name,group)].append(t["elapsed_us"])
                        if repeat:
                            outcomes[(name,group)]["deterministic"]+=same
                        outcomes[(name,group)]["bytes_agree"]+=len(row["text"].encode("utf-8"))==t["output_bytes"]
                        outcomes[(name,group)]["status_agrees"]+=row["status"]==t["status"]
                        outcomes[(name,group)]["parse_failed"]+=t["status"]=="parse_failed"
    for (name,group),values in sorted(totals.items()):
        n=len(values); counts=outcomes[name,group]
        yield {"version":name,"group":group,"documents":n//repetitions,"observations":n,
               "p50_us":statistics.median(values),"p95_us":sorted(values)[math.ceil(.95*n)-1],
               "attempts_per_second":n*1e6/sum(values) if sum(values)>0 else None,
               "identical_repeats":counts["deterministic"],
               "repeat_comparisons":n-n//repetitions,"bytes_agree":counts["bytes_agree"],
               "status_agrees":counts["status_agrees"],"parse_failed":counts["parse_failed"]}

def main():
    p=argparse.ArgumentParser()
    p.add_argument("manifest",type=Path)
    p.add_argument("--split",choices=("dev","heldout"),required=True)
    p.add_argument("--baseline",type=Path,nargs=2,required=True,metavar=("TIMED","CONTENT"))
    p.add_argument("--candidate",type=Path,nargs=2,required=True,metavar=("TIMED","CONTENT"))
    p.add_argument("--repetitions",type=int,default=3)
    a=p.parse_args()
    if not 2<=a.repetitions<=10: p.error("repetitions must be 2..10")
    cases=[c for c in json.loads(a.manifest.read_text()) if c["split"]==a.split]
    if not cases: p.error("empty split")
    tools=[("baseline",*map(Path.resolve,a.baseline)),("candidate",*map(Path.resolve,a.candidate))]
    for result in audit(cases,a.manifest.resolve().parent,tools,a.repetitions):
        print(json.dumps(result))
if __name__=="__main__": main()
