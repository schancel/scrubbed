#!/usr/bin/env python3
"""Domain-clustered paired bootstrap of macro F1 differences, aggregate only."""
import argparse
from collections import defaultdict
import json
from pathlib import Path
import random
from statistics import quantiles
from compare_corpus import probe, score, words

def main():
    p=argparse.ArgumentParser()
    p.add_argument("manifest",type=Path)
    p.add_argument("baseline",type=Path)
    p.add_argument("candidate",type=Path)
    p.add_argument("--split",choices=("dev","heldout"),required=True)
    p.add_argument("--replicates",type=int,default=1000)
    a=p.parse_args()
    if not 100<=a.replicates<=10000: p.error("replicates must be 100..10000")
    root=a.manifest.resolve().parent
    cases=[c for c in json.loads(a.manifest.read_text()) if c["split"]==a.split]
    if not cases: p.error("selected split is empty")
    groups=defaultdict(lambda:defaultdict(list))
    for start in range(0,len(cases),32):
        batch=cases[start:start+32]
        paths=[root/c["path"] for c in batch]
        base,_=probe([str(a.baseline.resolve())],paths)
        cand,_=probe([str(a.candidate.resolve())],paths)
        for i,(c,x,y) in enumerate(zip(batch,base,cand)):
            ref=words((root/c["gold"]).read_text())
            delta=score(ref,y["text"])[2]-score(ref,x["text"])[2]
            domain=c.get("registrable_domain") or c.get("host") or str(start+i)
            for group in ("all","corpus:"+str(c.get("corpus",c.get("dataset"))),
                          "lang:"+str(c.get("language"))):
                groups[group][domain].append(delta)
    for name,domains in sorted(groups.items()):
        blocks=[(sum(v),len(v)) for _,v in sorted(domains.items())]
        n=sum(x[1] for x in blocks); mean=sum(x[0] for x in blocks)/n
        rng=random.Random(20261205)
        samples=[]
        for _ in range(a.replicates):
            drawn=rng.choices(blocks,k=len(blocks))
            samples.append(sum(x[0] for x in drawn)/sum(x[1] for x in drawn))
        interval=None
        if len(blocks)>1:
            q=quantiles(samples,n=40,method="inclusive")
            interval=[q[0],q[-1]]
        print(json.dumps({"group":name,"pages":n,"domains":len(blocks),
                          "delta_macro_f1":mean,
                          "cluster_bootstrap_95":interval}))
if __name__=="__main__":main()
