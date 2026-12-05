#!/usr/bin/env python3
"""Evaluate a frozen native page classifier on separately-authored mixed pages."""
import argparse
import json
from pathlib import Path
import subprocess

from classifier_train import load_features, manifest, PRIMARY, PRESENCE

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--manifest",type=Path,required=True)
    p.add_argument("--feature-probe",required=True)
    p.add_argument("--classifier",required=True)
    a=p.parse_args()
    records=manifest(a.manifest,"validation")
    rows=load_features(a.manifest,records,a.feature_probe)
    r=subprocess.run([a.classifier],input="\n".join(json.dumps(x.tolist()) for _,x in rows)+"\n",capture_output=True,text=True,check=True,timeout=30)
    pred=[json.loads(line) for line in r.stdout.splitlines()]
    if len(rows)!=len(pred):raise ValueError("prediction count discrepancy")
    # This slice evaluates primary classification and verifies absence of
    # unsupported presence claims; it is not a real-world presence benchmark.
    results=[]
    for (row,_),p in zip(rows,pred):
        expected=[label for label in PRESENCE if row.get("presence",{}).get(label) is True]
        observed=[label for label,value,known in zip(PRESENCE,p["presence"],p["presenceKnown"]) if known and value>=.5]
        results.append({"language":row.get("language"),"expected_primary":row["page_type"],
            "observed_primary":PRIMARY[p["primary"]] if p["primary"]>=0 else None,
            "expected_presence":expected,"observed_presence":observed,
            "supported_presence":[label for label,known in zip(PRESENCE,p["presenceKnown"]) if known]})
    print(json.dumps({"records":len(records),"parsed":len(rows),"primary_correct":sum(r["expected_primary"]==r["observed_primary"] for r in results),"results":results},indent=2))
if __name__=="__main__":main()
