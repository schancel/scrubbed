#!/usr/bin/env python3
"""WCXB independently annotated Markdown comparison of legacy vs split children."""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "html_main_content"))
from compare_corpus import probe
from evaluate_structure import features


def article(row):
    if "documents" not in row:
        return row["text"]
    for doc in row["documents"]:
        if doc["type"]=="article":
            return doc["text"]
    for doc in row["documents"]:
        if doc.get("selection")=="compatibility-fallback":
            return doc["text"]
    return ""


def compare(reference, text):
    g,gp=features(reference); o,op=features(text)
    totals=Counter(pages=1,nonempty=bool(text))
    for k in g.keys() | o.keys():
        totals["expected:"+k]=g[k]
        totals["emitted:"+k]=o[k]
        totals["overlap:"+k]=min(g[k],o[k])
    cursor=0
    for idx,block in enumerate(gp):
        n=sum(block.values())
        if not n:
            continue
        region=("begin","middle","end")[min(2,3*idx//max(1,len(gp)))]
        totals["reference_blocks"]+=1
        totals[region+"_reference"]+=1
        totals["matched_blocks"]+=any(sum((block&other).values())/n>=.9 for other in op)
        for j in range(cursor,len(op)):
            if sum((block&op[j]).values())/n>=.9:
                totals["ordered_matched_blocks"]+=1
                totals[region+"_ordered_matched"]+=1
                cursor=j+1
                break
    return totals


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("manifest",type=Path)
    p.add_argument("wcxb_checkout",type=Path)
    p.add_argument("--probe",action="append",nargs=2,required=True,metavar=("NAME","BINARY"))
    p.add_argument("--partition",choices=("dev","validation","final"),required=True)
    p.add_argument("--allow-final",action="store_true")
    a=p.parse_args()
    if a.partition=="final" and not a.allow_final:
        p.error("explicit final admission required")
    root=a.manifest.resolve().parent
    cases=[c for c in json.loads(a.manifest.read_text()) if c.get("partition")==a.partition
           and c.get("corpus")=="corpus-wcxb-v2" and c.get("page_type")=="article"]
    if not cases:p.error("no annotated WCXB articles")
    results=defaultdict(Counter)
    for start in range(0,len(cases),32):
        batch=cases[start:start+32]
        refs=[]
        for c in batch:
            split,fileid=Path(c["path"]).stem.split("-",1)
            gold=json.loads((a.wcxb_checkout/split/"ground-truth"/(fileid+".json")).read_text())
            refs.append(gold["ground_truth"].get("main_content_markdown"))
        for name,binary in a.probe:
            rows,_=probe([binary],[root/c["path"] for c in batch])
            for ref,row in zip(refs,rows):
                if isinstance(ref,str) and ref.strip():
                    results[name].update(compare(ref,article(row)))
    for name,metrics in results.items():
        print(json.dumps({"tool":name,"partition":a.partition,**metrics}))

if __name__=="__main__":
    main()
