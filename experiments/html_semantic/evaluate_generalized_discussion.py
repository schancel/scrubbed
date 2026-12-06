#!/usr/bin/env python3
"""Development-only paired actual-stage discussion ablation.

Run the reviewed architecture_quality_probe built from one exact candidate.
The earlier graph option remains enabled in both routes; the only option
difference is generalized discussion ownership. Input/outputs remain local.
Never use this entry point for the sealed final.
"""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import subprocess

from evaluate_complete_threads import metrics, aggregate, paired_ci
from run_followup_final import verify_case_bytes


def run(binary, options, root, cases):
    rows=[]
    for start in range(0,len(cases),16):
        batch=cases[start:start+16]
        args=[str(binary),"ownership",json.dumps(options),"{}"]
        for c in batch:
            verify_case_bytes(c,root,True)
            args.extend([str(root/c["path"]),c.get("final_url") or c["url"]])
        try:
            result=subprocess.run(args,stdout=subprocess.PIPE,stderr=subprocess.PIPE,
                                  timeout=300,check=True)
            part=[json.loads(s) for s in result.stdout.splitlines()]
        except (OSError, ValueError, subprocess.SubprocessError):
            raise RuntimeError("private native stage probe failed") from None
        if len(part)!=len(batch) or any(not isinstance(r.get("documents"),list) for r in part):
            raise RuntimeError("native stage result cardinality mismatch")
        rows.extend(part)
    return rows


def summarize(cases,rows):
    data=[];statuses=Counter();graphs=Counter()
    for c,r in zip(cases,rows):
        data.append((c.get("publisher_family") or c["registrable_domain"],metrics(c,r,"markdown")))
        statuses[r["status"]]+=1
        for d in r["documents"]:
            if d["type"] not in ("discussion","forum"):continue
            graph=d.get("discussion-graph:v1") or {}
            graphs[graph.get("status","normal")]+=1
            for v in graph.get("vertices",[]):
                graphs["vertices"]+=1
                graphs["explicit_bodies"]+=bool(v.get("explicitBody"))
                graphs["unique_source_ids"]+=bool(v.get("sourceId"))
                graphs["outside_bodies"]+=bool(v.get("outsideBodyText"))
    return data,dict(statuses),dict(graphs)


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--binary",required=True,type=Path)
    p.add_argument("--cohort",nargs=3,action="append",required=True,
                   metavar=("LABEL","DEV_MANIFEST","SEAL"))
    args=p.parse_args()
    report={"binary_sha256":hashlib.sha256(args.binary.read_bytes()).hexdigest(),"cohorts":[]}
    for label,path,seal in args.cohort:
        manifest=Path(path).resolve()
        raw=manifest.read_bytes()
        if hashlib.sha256(raw).hexdigest()!=seal:raise ValueError("development seal mismatch")
        cases=json.loads(raw)
        if not cases or any(c["partition"]!="dev" for c in cases):
            raise ValueError("only approved development inputs are supported")
        entry={"cohort":label,"seal":seal,"pages":len(cases)}
        results=[]
        for mode,enabled in (("prior",False),("generalized",True)):
            options={"annotate-source-metadata":True,"include-discussion-graph":True}
            if enabled:options["generalize-discussion"]=True
            rows=run(args.binary,options,manifest.parent,cases)
            data,status,graph=summarize(cases,rows)
            results.append(data)
            entry[mode]={"metrics":aggregate(data),"status":status,"graph":graph}
        entry["paired"]=paired_ci(*results)
        report["cohorts"].append(entry)
    print(json.dumps(report,sort_keys=True,separators=(",",":")))


if __name__=="__main__":
    main()
