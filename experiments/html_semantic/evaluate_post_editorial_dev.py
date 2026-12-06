#!/usr/bin/env python3
"""Private prospective development-only registered-stage editorial ablations.

No source bodies, URL strings, per-case rows or private paths are published.
Fresh validation/final belongs exclusively to corpus coordinator.
"""
from __future__ import annotations
import argparse, collections, hashlib, json, subprocess
from pathlib import Path
from run_architecture_final import native
from run_generalization_final import FULL,DEPENDENCIES
from run_followup_final import aggregate_article,paired_article
from evaluate_generalization_editorial import article_metrics
from evaluate_structural_alignment import metrics as structure_metrics
from run_parallel_final import structures

def evaluate(manifest, probe, label, modes, historical=False):
    raw=manifest.read_bytes(); cases=json.loads(raw)
    if any("final" in p.lower() for p in manifest.parts[-2:]) or any(
        c.get("partition")=="final" or c.get("original_split","dev")!="dev" or
        c.get("split") not in (None,"dev","heldout","validation") for c in cases):
        raise ValueError("refusing final/unknown cohort")
    if any(c.get("partition")!="dev" and not (
        historical and c.get("partition") in (None, "validation") and
        c.get("split")=="heldout" and c.get("original_split","dev")=="dev")
        for c in cases):
        raise ValueError("fresh validation remains with corpus coordinator")
    cases=[c.copy() for c in cases if c.get("gold") and c.get("page_type","article") in
           ("article","civic","civic-notice","statistical-release","liveblog")]
    if not cases:raise ValueError("no article cases")
    root=manifest.parent
    for c in cases:
        if hashlib.sha256((root/c["path"]).read_bytes()).hexdigest()!=c["sha256"]:
            raise ValueError("source hash mismatch")
        # Historical semantic labels can predate reference hashing; snapshot
        # those bytes only for this offline nonfinal evaluation.
        digest=hashlib.sha256((root/c["gold"]).read_bytes()).hexdigest()
        c.setdefault("reference_sha256",digest)
        if c["reference_sha256"]!=digest:raise ValueError("reference hash mismatch")
    families=sorted({c.get("publisher_family") or c.get("registrable_domain") or "unknown" for c in cases})
    codes={f:f"family:{i+1:03}"for i,f in enumerate(families)}
    outcomes={}
    for mode,options in modes.items():
        m=collections.defaultdict(list);statuses=collections.defaultdict(collections.Counter)
        for start in range(0,len(cases),16):
            group=cases[start:start+16]
            if historical:
                # Historical label manifests predate the sealed fresh path
                # policy and can refer to original corpus absolute paths.
                # All bytes were checked above; this path is not final admission.
                cmd=[str(probe),"ownership",json.dumps(options,separators=(",",":")),"{}"]
                for c in group:cmd += [str(root/c["path"]),c.get("final_url") or c.get("url") or ("urn:scrubbed:unknown-source:"+c["sha256"])]
                proc=subprocess.run(cmd,stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=300,check=True)
                rows=[json.loads(x)for x in proc.stdout.splitlines()]
                if len(rows)!=len(group):raise ValueError("native record mismatch")
            else:
                rows=native(probe,dict(route="ownership",options=options),group,root,False)
            for c,row in zip(group,rows):
                f=c.get("publisher_family") or c.get("registrable_domain") or "unknown"
                size=(root/c["path"]).stat().st_size
                labels=("all","language:"+str(c.get("language","unknown")),"type:"+str(c.get("page_type","unknown")),
                       "size:"+("<64KiB" if size<65536 else "<1MiB" if size<1048576 else ">=1MiB"),codes[f])
                values=article_metrics(c,row,root,c)
                doc=next((x for x in row.get("documents",[])if x.get("type")=="article" or x.get("selection")=="compatibility-fallback"),{})
                if structures(c):
                    values.update(structure_metrics(structures(c),doc.get("text","")))
                for g in labels:
                    m[g].append((f,values));statuses[g][row.get("status","unknown").split("@")[0]]+=1
        outcomes[mode]=m
        for g,rows in m.items():
            yield dict(cohort=label,manifest_sha256=hashlib.sha256(raw).hexdigest(),mode=mode,
                       slice=g,families=len({f for f,_ in rows}),statuses=statuses[g],**aggregate_article(rows))
    if "prior" in outcomes:
        for mode,groups in outcomes.items():
            if mode=="prior":continue
            for g,rows in groups.items():
                yield dict(cohort=label,slice=g,pair=["prior",mode],**paired_article(outcomes["prior"][g],rows))

def main():
    p=argparse.ArgumentParser()
    p.add_argument("manifest",type=Path);p.add_argument("probe",type=Path)
    p.add_argument("--label",required=True);p.add_argument("--historical",action="store_true")
    p.add_argument("--candidate-options",type=json.loads,help="extra explicit registered stage options")
    p.add_argument("--joins",action="store_true")
    a=p.parse_args()
    prior={**FULL,**dict.fromkeys(DEPENDENCIES,True),**({"preserve-join-controls":True}if a.joins else {})}
    modes={"default":({"preserve-join-controls":True}if a.joins else {}),"prior":prior}
    if a.candidate_options is not None:modes["candidate"]={**prior,**a.candidate_options}
    for result in evaluate(a.manifest,a.probe,a.label,modes,a.historical):
        print(json.dumps(result,sort_keys=True,separators=(",",":")))
if __name__=="__main__":main()
