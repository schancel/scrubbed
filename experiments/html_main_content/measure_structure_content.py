#!/usr/bin/env python3
"""Check visible editorial retention and native output parity for structure variants.

Development/validation only; aggregate records, never source records or text.
"""
import argparse
import collections
import hashlib
import json
import pathlib
import random
import sys

from evaluate_structural_alignment import private_probe
from compare_corpus import words
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]/"html_semantic"))
from evaluate_general_pages import visible_markdown


def score(gold, output):
    overlap=sum((gold&output).values()); ref=sum(gold.values()); out=sum(output.values())
    p,r=overlap/max(1,out),overlap/max(1,ref)
    return p,r,2*p*r/(p+r) if p+r else 0,overlap,ref,out


def summarize(rows):
    n=max(1,rows["pages"])
    return {**rows,"macro_precision":rows["p"]/n,"macro_recall":rows["r"]/n,
            "macro_f1":rows["f"]/n,
            "micro_f1":2*rows["overlap"]/max(1,rows["ref"]+rows["out"])}


def interval(groups,base,other):
    rows=list(groups.values());rng=random.Random(333)
    if not rows:return []
    if all(x[base]["f"]==x[other]["f"] for x in rows):return [0,0]
    vals=[]
    for _ in range(2000):
        a,b,n=0.,0.,0
        for x in rng.choices(rows,k=len(rows)):
            a+=x[base]["f"];b+=x[other]["f"];n+=x[base]["pages"]
        vals.append(100*(b-a)/max(1,n))
    vals.sort();return [vals[49],vals[1949]]


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("manifest",type=pathlib.Path)
    ap.add_argument("--partition",choices=("dev","validation"),required=True)
    ap.add_argument("--articles",action="store_true")
    ap.add_argument("--mode",nargs=3,action="append",required=True)
    a=ap.parse_args()
    modes={name:[str(pathlib.Path(binary).resolve()),"--options",options]
           for name,binary,options in a.mode}
    base=next(iter(modes))
    raw=a.manifest.read_bytes()
    cases=[c for c in json.loads(raw) if c["partition"]==a.partition and c.get("gold")
           and (not a.articles or c.get("page_type")=="article")]
    parent=a.manifest.resolve().parent
    overall={k:collections.Counter() for k in modes}
    groups=collections.defaultdict(lambda:{k:collections.Counter() for k in modes})
    languages=collections.defaultdict(lambda:{k:collections.Counter() for k in modes})
    for start in range(0,len(cases),32):
        batch=cases[start:start+32]
        paths=[parent/c["path"] for c in batch]
        gold=[]
        for case,path in zip(batch,paths):
            if hashlib.sha256(path.read_bytes()).hexdigest()!=case["sha256"]:
                raise ValueError("private HTML differs from annotated capture")
            raw_ref=(parent/case["gold"]).read_bytes()
            if case.get("reference_sha256") and hashlib.sha256(raw_ref).hexdigest()!=case["reference_sha256"]:
                raise ValueError("private reference differs from annotation")
            gold.append(words(raw_ref.decode("utf-8")))
        baseline=None
        for mode,command in modes.items():
            rows=private_probe(command,paths)
            if mode==base:baseline=rows
            for c,g,row,original in zip(batch,gold,rows,baseline):
                p,r,f,o,ref,out=score(g,words(visible_markdown(row["text"])))
                v={"pages":1,"p":p,"r":r,"f":f,"overlap":o,"ref":ref,"out":out,
                   "nonempty":bool(row["text"]),
                   "byte_changes":row["text"]!=original["text"],
                   "status_changes":row["status"]!=original["status"],
                   "zero_overlap_nonempty":bool(row["text"]) and not o,
                   "low_precision_nonempty":bool(row["text"]) and p<.1}
                overall[mode].update(v)
                groups[c["registrable_domain"]][mode].update(v)
                languages[c.get("language") or "unknown"][mode].update(v)
    report={"partition":a.partition,"manifest_sha256":hashlib.sha256(raw).hexdigest(),
            "domain_count":len(groups),"mode":{},"language":{}}
    for mode,count in overall.items():
        report["mode"][mode]={**summarize(count),
            "paired_domain_cluster_f1_delta_pp_95":interval(groups,base,mode)}
    for language,values in languages.items():
        report["language"][language]={k:summarize(v) for k,v in values.items()}
    print(json.dumps(report,sort_keys=True))

if __name__=="__main__":main()
