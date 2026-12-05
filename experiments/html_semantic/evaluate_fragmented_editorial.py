#!/usr/bin/env python3
"""Matched historical/non-final development cluster experiment (never admit final).

No source text, identities or case paths are written. The corpus coordinator
may independently run the same probe on their sealed validation cohort.
"""
from __future__ import annotations
import argparse
import collections
import hashlib
import json
import subprocess
from pathlib import Path
from run_followup_final import article_metrics, aggregate_article, paired_article

MODES = ("baseline", "cluster", "baseline-joins", "cluster-joins")

def evaluate(manifest: Path, probe: Path, label: str, modes: list[str], language: str|None = None):
    raw = manifest.read_bytes()
    cases = json.loads(raw)
    assert isinstance(cases, list)
    # Explicitly restrict to developer-supplied non-final manifests. Historical
    # "heldout" labels in optimization-split-v1 denote original dev records
    # only. A role marked final or an ambiguous original split is not accepted.
    if "final" in manifest.as_posix().lower().split("/")[-2:] or any(
        c.get("partition") == "final" or c.get("original_split", "dev") != "dev" or
        c.get("split") not in (None, "dev", "heldout", "validation")
        for c in cases):
        raise ValueError("refusing final/unknown corpus")
    cases = [c for c in cases if language is None or c.get("language")==language]
    root = manifest.parent
    for c in cases:
        if hashlib.sha256((root/c["path"]).read_bytes()).hexdigest() != c["sha256"]:
            raise ValueError("source bytes changed")
        if c.get("reference_sha256") and hashlib.sha256((root/c["gold"]).read_bytes()).hexdigest()!=c["reference_sha256"]:
            raise ValueError("reference bytes changed")
    result={}
    for mode in modes:
        allrows=collections.defaultdict(list)
        counts=collections.Counter()
        for start in range(0,len(cases),24):
            batch=cases[start:start+24]
            proc=subprocess.run([str(probe),mode,*[str(root/c["path"]) for c in batch]],
                check=True,stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=180)
            rows=[json.loads(r) for r in proc.stdout.splitlines()]
            if len(rows)!=len(batch): raise ValueError("probe record count mismatch")
            for c,r in zip(batch,rows):
                channels=["all","language:"+str(c.get("language","unknown"))]
                family=c.get("publisher_family") or c.get("registrable_domain") or "unknown"
                m=article_metrics(c,r,root,c)
                for ch in channels:
                    allrows[ch].append((family,m));counts[ch]+=bool(r["selected"])
        result[mode]=allrows
        for ch,rows in allrows.items():
            yield dict(cohort=label, manifest_sha256=hashlib.sha256(raw).hexdigest(),mode=mode,
                slice=ch, families=len({f for f,_ in rows}), selected=counts[ch],**aggregate_article(rows))
    for candidate,baseline in (("cluster","baseline"),("cluster-joins","baseline-joins")):
        if candidate not in result or baseline not in result: continue
        for ch,rows in result[candidate].items():
            comp=paired_article(result[baseline][ch],rows)
            if comp is not None:
                yield dict(cohort=label,slice=ch,pair=[baseline,candidate],**comp)

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("manifest",type=Path)
    parser.add_argument("probe",type=Path)
    parser.add_argument("--label",required=True)
    parser.add_argument("--modes",default=",".join(MODES))
    parser.add_argument("--language")
    args=parser.parse_args()
    modes=args.modes.split(",")
    if not set(modes)<=set(MODES):raise ValueError("unknown modes")
    for row in evaluate(args.manifest,args.probe,args.label,modes,args.language):
        print(json.dumps(row,sort_keys=True,separators=(",",":")))

if __name__=="__main__":main()
