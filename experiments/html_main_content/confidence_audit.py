#!/usr/bin/env python3
"""Development-only score/quality diagnostic, no runtime confidence claim."""
import argparse
from collections import defaultdict
import json
import hashlib
from math import isfinite
from pathlib import Path
from statistics import mean
from compare_corpus import probe, score, words

def score_bucket(s):
    return "<150" if s<150 else "150-499" if s<500 else "500-1999" if s<2000 else ">=2000"

def margin_bucket(c):
    if len(c)<2: return "single"
    m=(c[0]["score"]-c[1]["score"])/max(abs(c[0]["score"]),1)
    return "tie" if m==0 else "<.1" if m<.1 else "<.5" if m<.5 else ">=.5"

def audit(manifest,content,diagnostic):
    cases=json.loads(manifest.read_text())
    if not cases or any(c["split"]!="dev" for c in cases): raise ValueError("development-only manifest required")
    groups=defaultdict(list)
    empty_reference=0
    root=manifest.resolve().parent
    for start in range(0,len(cases),32):
        batch=cases[start:start+32]
        paths=[root/c["path"] for c in batch]
        outputs,_=probe([str(content.resolve())],paths)
        diags,_=probe([str(diagnostic.resolve())],paths)
        for case,row,d in zip(batch,outputs,diags):
            if row["status"]!=d["status"]: raise ValueError("different probe status")
            ref=words((root/case["gold"]).read_text())
            if not ref:
                empty_reference+=1
                continue
            if "selectedBytes" in d and d["selectedBytes"]!=len(row["text"].encode()): raise ValueError("different probe byte length")
            p,r,f=score(ref,row["text"])
            c=d.get("candidates",[])
            buckets=["all","status:"+row["status"],"lang:"+str(case.get("language")),"style:"+str(case.get("style"))]
            if row["status"]=="selected":
                scores=[x["score"] for x in c]
                if ("selectedBytes" not in d or not scores or not isfinite(d["selectedScore"])
                        or not all(isfinite(s) for s in scores) or scores!=sorted(scores,reverse=True)):
                    raise ValueError("invalid diagnostic candidate scores")
                buckets += ["score:"+score_bucket(d["selectedScore"]), "top_margin:"+margin_bucket(c)]
            for group in buckets:
                groups[group].append((f,p,r,bool(row["text"])))
    yield {"group":"audit","manifest_sha256":hashlib.sha256(manifest.read_bytes()).hexdigest(),
           "total_pages":len(cases),"excluded_empty_reference":empty_reference,
           "probe_agreement":"status and UTF-8 byte length (not exact text identity)"}
    for name,rows in sorted(groups.items()):
        yield {"group":name,"pages":len(rows),"macro_f1":mean(x[0] for x in rows),
               "precision":mean(x[1] for x in rows),"recall":mean(x[2] for x in rows),
               "nonempty":sum(x[3] for x in rows),"nonempty_f1_lt_06":sum(x[3] and x[0]<.6 for x in rows),
               "zero_overlap_nonempty":sum(x[3] and x[1]==0 for x in rows)}
def main():
    p=argparse.ArgumentParser();p.add_argument("manifest",type=Path);p.add_argument("content",type=Path);p.add_argument("diagnostic",type=Path)
    a=p.parse_args()
    for row in audit(a.manifest,a.content,a.diagnostic):print(json.dumps(row))
if __name__=="__main__":main()
