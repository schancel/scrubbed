#!/usr/bin/env python3
"""Offline experimental page classifier. No source HTML/text is logged.

Model selection uses only group-disjoint out-of-fold development predictions.
Validation is evaluated once with the frozen selection/threshold/model.
The private manifest may contain explicit presence observations; unknown
presence labels never become negatives.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
import math
from pathlib import Path
import subprocess

import numpy as np
from sklearn.ensemble import RandomForestClassifier
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import accuracy_score, confusion_matrix, f1_score, precision_recall_fscore_support
from sklearn.model_selection import StratifiedGroupKFold
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import StandardScaler
from sklearn.tree import DecisionTreeClassifier

SCHEMA = "scrubbed.semantic-dom.v1"
PRIMARY = ["article", "forum", "listing", "collection", "documentation", "product", "service"]
PRESENCE = ["article", "discussion", "listing", "collection", "documentation", "product", "service", "liveblog", "table"]
N = 48
SEED = 20261205

def manifest(path, partition):
    records = json.loads(path.read_text())
    if not records or any(x.get("partition") != partition for x in records):
        raise ValueError("manifest must contain exclusively the requested partition")
    for r in records:
        if r.get("page_type") is not None and r["page_type"] not in PRIMARY:
            raise ValueError("unrecognized primary label")
        if not r.get("registrable_domain"):
            # Without a known independent group, do not admit to supervised fit.
            continue
        if not isinstance(r.get("presence", {}), dict):
            raise ValueError("presence must be a dictionary")
        if any(v is not None and not isinstance(v, bool) for v in r.get("presence", {}).values()):
            raise ValueError("presence must be boolean or null")
    return records

def load_features(manifest_path, records, probe):
    rows = []
    root = manifest_path.parent
    for i in range(0, len(records), 32):
        batch = records[i:i+32]
        paths = [str(root / r["path"]) for r in batch]
        proc = subprocess.run([probe, *paths], capture_output=True, text=True, check=True, timeout=120)
        result = [json.loads(line) for line in proc.stdout.splitlines()]
        if len(result) != len(batch):
            raise ValueError("feature probe row count disagreement")
        for r, row in zip(batch, result):
            if row.get("schema") != SCHEMA:
                raise ValueError("feature schema disagreement")
            if row.get("status") == "ok":
                x = row["features"]
                if len(x) != N or not all(math.isfinite(v) for v in x):
                    raise ValueError("invalid feature vector")
                rows.append((r, np.asarray(x, dtype=np.float32)))
            elif row.get("status") not in ("parse_failed", "invalid_tree"):
                raise ValueError("invalid feature status")
    return rows

def make_model(name):
    if name == "logistic":
        return make_pipeline(StandardScaler(), LogisticRegression(max_iter=1000, C=.5, random_state=SEED, class_weight="balanced"))
    if name == "tree":
        return DecisionTreeClassifier(max_depth=6, min_samples_leaf=8, random_state=SEED, class_weight="balanced")
    if name == "forest":
        return RandomForestClassifier(n_estimators=16, max_depth=6, min_samples_leaf=4, random_state=SEED, class_weight="balanced", n_jobs=1)
    raise ValueError("unrecognized model")

def aligned(model, x, classes):
    raw = model.predict_proba(x)
    out = np.zeros((len(x), classes))
    out[:, model.classes_.astype(int)] = raw
    return out

def rule(x):
    # Explicit positive structural evidence, no asserted calibrated probability.
    result = np.zeros((len(x), len(PRIMARY)))
    for i, v in enumerate(x):
        if v[41] or v[42] or v[16] or v[14]:
            result[i,0] = 1
        elif v[43] or (v[29] and v[30]):
            result[i,1] = 1
        elif v[25] >= 1 and v[19] >= 3:
            result[i,4] = 1
        elif v[13] >= .4 and v[7] >= .3:
            result[i,2] = 1
    return result

def threshold_for(y, scores, target=.8):
    confidence = scores.max(axis=1)
    correct = scores.argmax(axis=1) == y
    # Freeze candidate thresholds from out-of-fold development only. Require
    # at least 20 examples; no claim this is a calibrated probability.
    candidates = sorted(set([.0, .25, .4, .5, .6, .7, .8, .9, .95, 1.0]))
    for t in candidates:
        selected = confidence >= t
        selected &= confidence > 0
        if selected.sum() >= 20 and correct[selected].mean() >= target:
            return t
    return 1.01

def metrics(y, scores, threshold):
    confidence = scores.max(axis=1)
    prediction = scores.argmax(axis=1)
    prediction[(confidence < threshold) | (confidence <= 0)] = len(PRIMARY)
    p,r,f,n = precision_recall_fscore_support(y,prediction,labels=range(len(PRIMARY)),zero_division=0)
    selected = prediction != len(PRIMARY)
    bins=[]
    for i in range(10):
        lo, hi = i / 10, (i + 1) / 10
        mask = (confidence >= lo) & (confidence < hi if i < 9 else confidence <= 1.000001)
        if mask.any():
            bins.append({"lower":round(float(lo),1),"count":int(mask.sum()),"accuracy":float((scores.argmax(axis=1)[mask]==y[mask]).mean()),"mean_score":float(confidence[mask].mean())})
    return {"pages":len(y),"macro_f1":float(f.mean()),"accuracy":float(accuracy_score(y,prediction)),
            "coverage":float(selected.mean()),"selected_accuracy":float((prediction[selected]==y[selected]).mean()) if selected.any() else None,
            "per_class":{c:{"precision":float(p[i]),"recall":float(r[i]),"f1":float(f[i]),"support":int(n[i])} for i,c in enumerate(PRIMARY)},
            "confusion_with_unknown":confusion_matrix(y,prediction,labels=range(len(PRIMARY)+1)).tolist(),
            "reliability_bins":bins,"threshold":threshold}

def dataset(rows):
    v=[(r,x) for r,x in rows if r.get("page_type") in PRIMARY and r.get("registrable_domain")]
    return [r for r,x in v], np.stack([x for r,x in v]), np.array([PRIMARY.index(r["page_type"]) for r,x in v]), np.array([r["registrable_domain"] for r,x in v])

def serialize(model):
    if hasattr(model, "named_steps"):
        s=model.named_steps["standardscaler"]; m=model.named_steps["logisticregression"]
        return {"kind":"logistic","mean":s.mean_.tolist(),"scale":s.scale_.tolist(),"coef":m.coef_.tolist(),"intercept":m.intercept_.tolist(),"classes":m.classes_.tolist()}
    trees=model.estimators_ if hasattr(model,"estimators_") else [model]
    return {"kind":"trees","classes":model.classes_.tolist(),"trees":[{"left":t.tree_.children_left.tolist(),"right":t.tree_.children_right.tolist(),"feature":t.tree_.feature.tolist(),"threshold":t.tree_.threshold.tolist(),"values":(t.tree_.value[:,0,:]/np.maximum(t.tree_.value[:,0,:].sum(axis=1,keepdims=True),1e-30)).tolist()} for t in trees]}

def train_presence(rows):
    heads={}
    for label in PRESENCE:
        observed=[(r,x,r["presence"][label]) for r,x in rows if r.get("registrable_domain") and isinstance(r.get("presence",{}).get(label),bool)]
        # Sparse authored labels alone don't establish useful cross-publisher models.
        if any(sum(y==o for _,_,y in observed)<20 or len({r["registrable_domain"] for r,_,y in observed if y==o})<5 for o in (True,False)):
            heads[label]={"status":"unsupported","positive":sum(y for _,_,y in observed),"negative":sum(not y for _,_,y in observed)}
            continue
        x=np.stack([x for _,x,_ in observed]);y=np.asarray([y for _,_,y in observed],dtype=int);g=np.asarray([r["registrable_domain"] for r,_,_ in observed])
        model=make_model("logistic")
        oof=np.zeros((len(y),2))
        for train,test in StratifiedGroupKFold(n_splits=3,shuffle=True,random_state=SEED).split(x,y,g):
            if len(np.unique(y[train]))<2:break
            model.fit(x[train],y[train]);oof[test]=model.predict_proba(x[test])
        else:
            model.fit(x,y)
            heads[label]={"status":"trained","model":serialize(model),"positive":int(y.sum()),"negative":int((1-y).sum()),"oof_f1":float(f1_score(y,oof.argmax(axis=1)))}
            continue
        heads[label]={"status":"unsupported","positive":int(y.sum()),"negative":int((1-y).sum())}
    return heads

def main():
    p=argparse.ArgumentParser(); p.add_argument("--dev",type=Path,required=True);p.add_argument("--validation",type=Path,required=True);p.add_argument("--probe",required=True);p.add_argument("--out",type=Path,required=True);p.add_argument("--cache",type=Path)
    a=p.parse_args();a.out.mkdir(mode=0o700,parents=True,exist_ok=False)
    dev=manifest(a.dev,"dev"); val=manifest(a.validation,"validation")
    for k in ("registrable_domain","sha256"):
        if {r.get(k) for r in dev if r.get(k)} & {r.get(k) for r in val if r.get(k)}:raise ValueError(f"cross-partition {k}")
    drows=load_features(a.dev,dev,a.probe)
    dr,x,y,g=dataset(drows)
    folds=list(StratifiedGroupKFold(n_splits=3,shuffle=True,random_state=SEED).split(x,y,g))
    report={"schema":SCHEMA,"dev":{"records":len(dev),"parsed":len(drows),"known_primary_parsed":len(y)},"dev_manifest_sha256":hashlib.sha256(a.dev.read_bytes()).hexdigest(),"validation_manifest_sha256":hashlib.sha256(a.validation.read_bytes()).hexdigest(),"out_of_fold":{}}
    choices={}
    for name in ("rule","logistic","tree","forest"):
        oof=np.zeros((len(y),len(PRIMARY)))
        if name=="rule":
            oof=rule(x)
        else:
            for train,test in folds:
                model=make_model(name);model.fit(x[train],y[train]);oof[test]=aligned(model,x[test],len(PRIMARY))
        threshold=threshold_for(y,oof)
        report["out_of_fold"][name]={"raw":metrics(y,oof,0),"selective":metrics(y,oof,threshold)}
        choices[name]=(report["out_of_fold"][name]["raw"]["macro_f1"],threshold)
    # Fit chosen model, freeze before any validation feature extraction.
    selected=max(("logistic","tree","forest"),key=lambda n:choices[n][0]); threshold=choices[selected][1]
    model=make_model(selected);model.fit(x,y)
    heads=train_presence(drows)
    artifact={"schema":SCHEMA,"primary_labels":PRIMARY,"presence_labels":PRESENCE,"selected":selected,"threshold":threshold,"model":serialize(model),"presence":heads}
    (a.out/"model.json").write_text(json.dumps(artifact,sort_keys=True,separators=(",",":")))
    modelhash=hashlib.sha256((a.out/"model.json").read_bytes()).hexdigest()
    report.update({"selected":selected,"model_sha256":modelhash,"presence":{k:{a:b for a,b in v.items() if a!="model"} for k,v in heads.items()}})
    vrows=load_features(a.validation,val,a.probe)
    vr,vx,vy,vg=dataset(vrows);scores=aligned(model,vx,len(PRIMARY))
    report["validation"]={"records":len(val),"parsed":len(vrows),"known_primary_parsed":len(vy),"rule":metrics(vy,rule(vx),0),"raw":metrics(vy,scores,0),"selective":metrics(vy,scores,threshold)}
    for field in ("language","dataset"):
        slices=defaultdict(list)
        for i,r in enumerate(vr):slices[str(r.get(field) or "unknown")].append(i)
        report["validation"][field]={k:metrics(vy[ids],scores[ids],threshold) for k,ids in sorted(slices.items())}
    # Keep native parity verification vectors private, numeric only.
    np.savez(a.out/"parity.npz",features=vx,probabilities=scores)
    (a.out/"report.json").write_text(json.dumps(report,indent=2))
    print(json.dumps({"selected":selected,"validation_macro_f1":report["validation"]["raw"]["macro_f1"],"validation_coverage":report["validation"]["selective"]["coverage"],"model_sha256":modelhash}))
if __name__=="__main__":main()
