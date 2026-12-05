#!/usr/bin/env python3
"""Evaluate immutable native classifier on a fixed partition; aggregate only."""
import argparse
from collections import Counter, defaultdict
import json
import math
from pathlib import Path
import statistics
import subprocess

PRIMARY=("article","forum","listing","collection","documentation","product","service")
PRESENCE=("article","discussion","listing","collection","documentation","product","service","liveblog","table")


def run(cases,root,feature,classifier):
    groups=defaultdict(Counter)
    times=[]
    for start in range(0,len(cases),32):
        batch=cases[start:start+32]
        output=subprocess.run([feature,*map(str,(root/c["path"] for c in batch))],
                              check=True,capture_output=True,text=True,timeout=180)
        features=[json.loads(line) for line in output.stdout.splitlines()]
        if len(features)!=len(batch):
            raise ValueError("feature count mismatch")
        parsed=[(c,f["features"]) for c,f in zip(batch,features) if f["status"]=="ok"]
        for c,f in zip(batch,features):
            for group in ("all","lang:"+str(c.get("language"))):
                groups[group]["pages"]+=1
                groups[group]["parse_or_feature_failed"]+=f["status"]!="ok"
                groups[group]["primary_known_total"]+=c.get("page_type") in PRIMARY
                for label in PRESENCE:
                    groups[group][f"presence:{label}:explicit_labels"]+=c.get("presence",{}).get(label) is not None
        if not parsed:
            continue
        result=subprocess.run([classifier],input="\n".join(json.dumps(v) for _,v in parsed)+"\n",
                              check=True,capture_output=True,text=True,timeout=180)
        predictions=[json.loads(line) for line in result.stdout.splitlines()]
        if len(predictions)!=len(parsed):
            raise ValueError("classifier count mismatch")
        for (c,_),p in zip(parsed,predictions):
            primary=p["primary"]
            predicted=PRIMARY[primary] if 0<=primary<len(PRIMARY) else "unknown"
            expected=c.get("page_type")
            times.append(p["elapsed_ns"])
            confidence=max(p["scores"])
            # Calibration describes raw top-ranked score, while selective
            # accuracy describes the independently gated/abstained decision.
            raw_top=PRIMARY[max(range(len(PRIMARY)),key=lambda i:p["scores"][i])]
            for group in ("all","lang:"+str(c.get("language"))):
                m=groups[group]
                m["parsed"]+=1
                m["abstained"]+=predicted=="unknown"
                if expected in PRIMARY:
                    m["primary_known_parsed"]+=1
                    m["primary_correct"]+=predicted==expected
                    m["primary_selected"]+=predicted!="unknown"
                    m["primary_selected_correct"]+=predicted==expected
                    m["confusion:"+expected+":"+predicted]+=1
                    bin_id=min(9,math.floor(confidence*10))
                    m[f"calibration:{bin_id}:count"]+=1
                    m[f"calibration:{bin_id}:confidence_sum"]+=confidence
                    m[f"calibration:{bin_id}:correct"]+=raw_top==expected
                    m["raw_top_correct"]+=raw_top==expected
                for label,score,known in zip(PRESENCE,p["presence"],p["presenceKnown"]):
                    truth=c.get("presence",{}).get(label)
                    if truth is not None:
                        m[f"presence:{label}:parsed_explicit_labels"]+=1
                        m[f"presence:{label}:supported"]+=bool(known)
                        if known:
                            m[f"presence:{label}:correct"]+=(score>=.5)==truth
    for group,m in sorted(groups.items()):
        report={"group":group,**m}
        if group=="all" and times:
            report["inference_p50_ns"]=statistics.median(times)
            report["inference_p95_ns"]=sorted(times)[math.ceil(.95*len(times))-1]
        yield report


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("manifest",type=Path);p.add_argument("feature");p.add_argument("classifier")
    p.add_argument("--partition",required=True,choices=("dev","validation","final"))
    p.add_argument("--allow-final",action="store_true")
    a=p.parse_args()
    if a.partition=="final" and not a.allow_final:p.error("explicit final admission required")
    cases=[c for c in json.loads(a.manifest.read_text()) if c.get("partition")==a.partition]
    if not cases:p.error("empty partition")
    for row in run(cases,a.manifest.resolve().parent,a.feature,a.classifier):
        print(json.dumps(row))

if __name__=="__main__":
    main()
