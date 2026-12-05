#!/usr/bin/env python3
"""Development-only paired plain-text extraction diagnostic."""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
import random
from statistics import quantiles
import sys
sys.path.insert(0,str(Path(__file__).resolve().parent.parent/"html_main_content"))
from compare_corpus import probe, score, words

def aggregate(rows):
    n=len(rows)
    values={k:[sum(row[k][i] for row in rows)/n for i in range(3)] for k in ("unconditioned","conditioned")}
    values["delta"]=[b-a for a,b in zip(values["unconditioned"],values["conditioned"])]
    return {"pages":n,**values,"eligible":sum(row["eligible"] for row in rows),
            "changed":sum(row["changed"] for row in rows),
            "improved":sum(row["conditioned"][2]>row["unconditioned"][2] for row in rows),
            "worsened":sum(row["conditioned"][2]<row["unconditioned"][2] for row in rows),
            "reasons":dict(Counter(row["reason"] for row in rows))}

def cluster_interval(rows,seed=20261205):
    by_domain=defaultdict(list)
    for row in rows:
        by_domain[row["domain"]].append(row["conditioned"][2]-row["unconditioned"][2])
    blocks=[(sum(v),len(v)) for _,v in sorted(by_domain.items())]
    rng=random.Random(seed)
    draws=[rng.choices(blocks,k=len(blocks)) for _ in range(1000)]
    vals=[sum(a for a,_ in d)/sum(b for _,b in d) for d in draws]
    q=quantiles(vals,n=40,method="inclusive")
    return [q[0],q[-1]]

def main():
    p=argparse.ArgumentParser();p.add_argument("--dev",type=Path,required=True);p.add_argument("--probe",required=True)
    a=p.parse_args()
    records=json.loads(a.dev.read_text())
    if not records or any(x.get("partition")!="dev" for x in records):
        raise ValueError("development partition only")
    news=[x for x in records if x.get("page_type")=="article"]
    rows=[]
    for start in range(0,len(news),32):
        batch=news[start:start+32]
        path=a.dev.parent
        results,_=probe([a.probe],[path/x["path"] for x in batch])
        for i,(case,result) in enumerate(zip(batch,results)):
            gold=words((path/case["gold"]).read_text())
            if not result["changed"] and result["conditioned"]!=result["unconditioned"]:
                raise ValueError("unchanged projection mismatch")
            if result["changed"] and (not result["eligible"] or result["primary"]==0 or result["status"]!="article"):
                raise ValueError("unsafe projection change")
            rows.append({"unconditioned":score(gold,result["unconditioned"]),"conditioned":score(gold,result["conditioned"]),
                         "language":case.get("language") or "unknown","dataset":case.get("dataset") or "unknown",
                         "domain":case.get("registrable_domain") or f"unknown-{start+i}",
                         **{k:result[k] for k in ("eligible","changed","reason")}})
    overall=aggregate(rows)
    overall["domain_cluster_bootstrap_95"]=cluster_interval(rows)
    overall["retain"]=overall["delta"][2]>=.0025 and overall["delta"][1]>=0 and overall["domain_cluster_bootstrap_95"][0]>0
    out={"all":overall}
    for field in ("language","dataset"):
        groups=defaultdict(list)
        for row in rows:groups[row[field]].append(row)
        out[field]={k:aggregate(v) for k,v in sorted(groups.items())}
    print(json.dumps(out,indent=2))
if __name__=="__main__":main()
