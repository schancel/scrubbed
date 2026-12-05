#!/usr/bin/env python3
"""Authored exact-label block experiment. No private source text in outputs.

Text nodes are intentionally atomic research units, not a production block
representation. Exact labels exclude duplicate/ambiguous source units; unknown
is never used as a negative. Only independently authored fixture manifests
are accepted, never a natural corpus with approximated token-overlap labels.
"""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
import subprocess
import unicodedata
import numpy as np
from sklearn.metrics import precision_recall_fscore_support, confusion_matrix
from classifier_train import make_model, aligned, manifest

CLASSES = ["article", "discussion", "other", "chrome"]
N = len(CLASSES)
DIM = 25
MAX_BLOCKS = 8192
NO_OWNER = 2**32-1

def norm(text):
    return " ".join(unicodedata.normalize("NFC",text).split())

def labels(record, blocks):
    required=defaultdict(set)
    forbidden_sets=[]
    contradictory=set()
    for doc in record["documents"]:
        kind=doc["type"]
        target=kind if kind in ("article","discussion") else "other"
        positives={norm(t) for t in doc["required"]}
        negatives={norm(t) for t in doc["forbidden"]}
        contradictory.update(positives & negatives)
        for t in positives:
            required[t].add(target)
        forbidden_sets.append(negatives)
    forbidden=set.intersection(*forbidden_sets) if forbidden_sets else set()
    text=[norm(x["text"]) for x in blocks]
    counts=Counter(text)
    y=np.full(len(text),-1)
    matched=set()
    for i,t in enumerate(text):
        if counts[t]!=1 or t in contradictory:
            continue
        if len(required.get(t,()))==1:
            y[i]=CLASSES.index(next(iter(required[t])))
            matched.add(t)
        elif t not in required and t in forbidden:
            y[i]=CLASSES.index("chrome")
    return y, sum(len(k)==1 and t not in contradictory for t,k in required.items()), len(matched)

def features(blocks, contextual):
    x=np.asarray([b["features"] for b in blocks],dtype=float).reshape(-1,DIM)
    if not np.isfinite(x).all():raise ValueError("nonfinite block feature")
    if not contextual:return x
    neighbor=np.zeros((len(x),2*(DIM+1)))
    for i,b in enumerate(blocks):
        for d,j in [(-1,0),(1,DIM+1)]:
            if 0<=i+d<len(blocks) and blocks[i+d]["owner"]==b["owner"]:
                neighbor[i,j]=1
                neighbor[i,j+1:j+1+DIM]=x[i+d]
    return np.concatenate([x,neighbor],axis=1)

def load(path,partition,probe):
    records=manifest(path,partition)
    if any(r.get("dataset")!="AuthoredSemantic-v1" or r.get("label_basis")!="independently-authored-regions" or not r.get("documents") for r in records):
        raise ValueError("explicit authored document annotations required")
    pages=[]
    for r in records:
        out=subprocess.run([probe,str(path.parent / r["path"])],capture_output=True,text=True,check=True,timeout=10)
        row=json.loads(out.stdout)
        if row.get("schema")!="scrubbed.atomic-block-research.v1" or row.get("status")!="ok":
            raise ValueError("probe failed")
        blocks=row["blocks"]
        if len(blocks)>MAX_BLOCKS or any(b["node"]>=c["node"] for b,c in zip(blocks,blocks[1:])):
            raise ValueError("invalid source-ordered block sequence")
        y,required,matched=labels(r,blocks)
        pages.append((blocks,y,required,matched))
    return pages

def model_fit(dev,contextual):
    X=np.concatenate([features(b,contextual)[y>=0] for b,y,*_ in dev])
    Y=np.concatenate([y[y>=0] for _,y,*_ in dev])
    if set(Y)!=set(range(N)):raise ValueError("some classes lack known training evidence")
    return make_model("logistic").fit(X,Y)

def rule(b):
    x=b["features"]
    if b["hard_chrome"]:return 3
    if x[8] and x[9]:return 1
    if x[7]:return 0
    if x[8]:return 1
    return 2

def constrained(scores,blocks):
    log=np.log(np.maximum(scores,1e-15))
    for i,b in enumerate(blocks):
        if b["hard_chrome"]:
            log[i,:]=-1e9
            log[i,3]=0
    return log

def transition_model(dev):
    # Laplace smoothing; no pseudo labels, cross-owner transitions or
    # transitions across unknown labels. Fixed 4x4 immutable matrix.
    counts=np.ones((N,N))
    for blocks,y,*_ in dev:
        for i in range(1,len(y)):
            if y[i]>=0 and y[i-1]>=0 and blocks[i]["owner"]==blocks[i-1]["owner"]:
                counts[y[i-1],y[i]]+=1
    return np.log(counts/counts.sum(axis=1,keepdims=True))

def viterbi(log,blocks,transition):
    # Bounded dynamic program: <= 8192 blocks, 4 states, O(16*n).
    # Ownership changes and explicit chrome boundaries reset continuity.
    if len(blocks)>MAX_BLOCKS:raise ValueError("block bound exceeded")
    if not blocks:return np.zeros(0,dtype=int)
    state=np.full((len(blocks),N),-1e100)
    prev=np.full((len(blocks),N),-1,dtype=np.int8)
    state[0]=log[0]
    def boundary(i):
        return blocks[i]["owner"]!=blocks[i-1]["owner"] or blocks[i]["hard_chrome"] or blocks[i-1]["hard_chrome"]
    for i in range(1,len(blocks)):
        if boundary(i):
            state[i]=log[i]
        else:
            scores=state[i-1,:,None]+.5*transition
            prev[i]=np.argmax(scores,axis=0)
            state[i]=scores[prev[i],np.arange(N)]+log[i]
    path=np.zeros(len(blocks),dtype=int)
    path[-1]=state[-1].argmax()
    for i in range(len(blocks)-2,-1,-1):
        path[i]=state[i].argmax() if boundary(i+1) else prev[i+1,path[i+1]]
    return path

def evaluate(pages,predictions):
    y=np.concatenate([x[1][x[1]>=0] for x in pages])
    p=np.concatenate([p[x[1]>=0] for x,p in zip(pages,predictions)])
    pr,re,f,s=precision_recall_fscore_support(y,p,labels=range(N),zero_division=0)
    return {"known":len(y),"accuracy":float((p==y).mean()),"macro_f1":float(f.mean()),
        "per_class":{c:{"support":int(s[i]),"precision":float(pr[i]),"recall":float(re[i]),"f1":float(f[i])} for i,c in enumerate(CLASSES)},
        "article_as_discussion":int(((y==0)&(p==1)).sum()),
        "discussion_as_article":int(((y==1)&(p==0)).sum()),
        "confusion":confusion_matrix(y,p,labels=range(N)).tolist()}

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--dev",type=Path,required=True);p.add_argument("--validation",type=Path,required=True);p.add_argument("--probe",required=True)
    a=p.parse_args()
    for key in ("registrable_domain","sha256"):
        dev_keys={r[key] for r in manifest(a.dev,"dev")}
        val_keys={r[key] for r in manifest(a.validation,"validation")}
        if dev_keys & val_keys:raise ValueError(f"partition overlap: {key}")
    dev=load(a.dev,"dev",a.probe)
    local=model_fit(dev,False);ctx=model_fit(dev,True)
    transition=transition_model(dev)
    # All model settings and transition strength fixed before loading val.
    validation=load(a.validation,"validation",a.probe)
    result={}
    for name,pages in (("dev_fit",dev),("validation",validation)):
        by_name=defaultdict(list)
        for blocks,y,*_ in pages:
            by_name["rules"].append(np.asarray([rule(b) for b in blocks]))
            by_name["local"].append(constrained(aligned(local,features(blocks,False),N),blocks).argmax(axis=1))
            log=constrained(aligned(ctx,features(blocks,True),N),blocks)
            by_name["context"].append(log.argmax(axis=1))
            by_name["sequence"].append(viterbi(log,blocks,transition))
        result[name]={"pages":len(pages),"blocks":sum(len(b) for b,*_ in pages),
            "required_exact_units":sum(r for _,_,r,_ in pages),
            "matched_exact_units":sum(m for *_,m in pages),
            "models":{k:evaluate(pages,v) for k,v in by_name.items()}}
    vals=result["validation"]["models"]
    seq=vals["sequence"]
    def accept(b):
        return seq["macro_f1"] >= b["macro_f1"]+.02 and all(seq["per_class"][c]["recall"]>=b["per_class"][c]["recall"] for c in ("article","discussion")) and all(seq[k]<=b[k] for k in ("article_as_discussion","discussion_as_article"))
    result["sequence_retention_criterion_pass"]=all(accept(vals[k]) for k in ("context","rules"))
    print(json.dumps(result,indent=2))
if __name__=="__main__":main()
