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

MODES = ("baseline", "cluster", "unclassified", "baseline-joins", "cluster-joins", "unclassified-joins")

def evaluate(manifest: Path, probe: Path, label: str, modes: list[str], language: str|None = None, article_labels: bool = False):
    raw = manifest.read_bytes()
    cases = json.loads(raw)
    assert isinstance(cases, list)
    # Explicitly restrict to developer-supplied non-final manifests. Historical
    # "heldout" labels in optimization-split-v1 denote original dev records
    # only. A role marked final or an ambiguous original split is not accepted.
    if any("final" in p.lower() for p in manifest.parts[-2:]) or any(
        c.get("partition") == "final" or c.get("original_split", "dev") != "dev" or
        c.get("split") not in (None, "dev", "heldout", "validation")
        for c in cases):
        raise ValueError("refusing final/unknown corpus")
    cases = [c for c in cases if (language is None or c.get("language")==language) and
             (not article_labels or c.get("gold") and c.get("page_type") in
              ("article","statistical-release","civic","civic-notice","liveblog"))]
    if not cases: raise ValueError("no article cases")
    families=sorted({c.get("publisher_family") or c.get("registrable_domain") or "unknown" for c in cases})
    family_codes={f:f"family:{i+1:03}" for i,f in enumerate(families)}
    manifest_hash=hashlib.sha256(raw).hexdigest()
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
                family=c.get("publisher_family") or c.get("registrable_domain") or "unknown"
                size=(root/c["path"]).stat().st_size
                channels=["all","language:"+str(c.get("language","unknown")),
                          "type:"+str(c.get("page_type","unknown")),
                          "size:"+("<64KiB" if size<65536 else "<1MiB" if size<1048576 else ">=1MiB"),
                          family_codes[family]]
                m=article_metrics(c,r,root,c)
                for ch in channels:
                    allrows[ch].append((family,m));counts[ch]+=bool(r["selected"])
        result[mode]=allrows
        for ch,rows in allrows.items():
            yield dict(cohort=label, manifest_sha256=manifest_hash,mode=mode,
                slice=ch, families=len({f for f,_ in rows}), selected=counts[ch],**aggregate_article(rows))
    for candidate,baseline in (("cluster","baseline"),("cluster-joins","baseline-joins"),
                               ("unclassified","baseline"),("unclassified-joins","baseline-joins")):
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
    parser.add_argument("--article-labels",action="store_true")
    args=parser.parse_args()
    modes=args.modes.split(",")
    if not set(modes)<=set(MODES):raise ValueError("unknown modes")
    for row in evaluate(args.manifest,args.probe,args.label,modes,args.language,args.article_labels):
        print(json.dumps(row,sort_keys=True,separators=(",",":")))

if __name__=="__main__":main()
