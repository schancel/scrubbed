#!/usr/bin/env python3
"""Paired actual Markdown primary-document evaluation; aggregate-only.

Known primary labels guide evaluation projection, not extraction. Unknown
labels retain the first source-ordered emitted document; no inferred type.
Never concatenate unrelated children to game an ordinary main-content gold.
"""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
import random
from statistics import quantiles
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"html_main_content"))
from compare_corpus import probe,score,words
from evaluate_structure import PARSER


def visible_markdown(text):
    pieces=[]
    for token in PARSER.parse(text):
        if token.type in ("fence","code_block"):
            pieces.append(token.content)
        elif token.type=="inline":
            line=[]
            for child in token.children or []:
                if child.type in ("text","code_inline"):
                    line.append(child.content)
                elif child.type in ("softbreak","hardbreak"):
                    line.append(" ")
                elif child.type=="image":
                    line.append(child.content)
            pieces.append("".join(line))
    return "\n".join(pieces)


def primary(row,kind):
    if "documents" not in row:
        return row["text"],None,1 if row["text"] else 0
    docs=row["documents"]
    if not docs:
        return "",None,0
    if kind:
        target=next((d for d in docs if d["type"]==kind),None)
        if target is None and kind=="forum":
            target=next((d for d in docs if d["type"]=="discussion"),None)
        if target is None:
            target=next((d for d in docs if d.get("selection")=="compatibility-fallback"),None)
        if target is None:
            # No correct label: evaluate first useful output instead of
            # declaring content absent merely because its type is wrong.
            target=docs[0]
    else:
        target=docs[0]
    return target["text"],target["type"],len(docs)


def bootstrap(domains):
    blocks=[(sum(v),len(v)) for _,v in sorted(domains.items())]
    if len(blocks)<2:
        return None
    rng=random.Random(20261205)
    draws=[]
    for _ in range(1000):
        sampled=rng.choices(blocks,k=len(blocks))
        draws.append(sum(b[0] for b in sampled)/sum(b[1] for b in sampled))
    qs=quantiles(draws,n=40,method="inclusive")
    return [qs[0],qs[-1]]


def evaluate(cases,root,legacy,candidate):
    metrics=defaultdict(Counter); deltas=defaultdict(lambda:defaultdict(list))
    for start in range(0,len(cases),32):
        batch=cases[start:start+32]
        paths=[root/c["path"] for c in batch]
        old,_=probe([legacy],paths); new,_=probe([candidate],paths)
        for case,a,b in zip(batch,old,new):
            ref=words((root/case["gold"]).read_text())
            kind=case.get("page_type")
            domain=case.get("registrable_domain") or case.get("host") or str(start)
            size=(root/case["path"]).stat().st_size
            buckets=("all","type:"+str(kind),"lang:"+str(case.get("language")),
                "corpus:"+str(case.get("corpus",case.get("dataset"))),
                "size:"+("<64KiB" if size<65536 else "<1MiB" if size<1048576 else ">=1MiB"))
            scores=[]
            for name,row in (("legacy",a),("semantic",b)):
                text,typ,n=primary(row,kind)
                visible=visible_markdown(text)
                p,r,f=score(ref,visible)
                scores.append(f)
                actual=words(visible)
                common=sum((ref&actual).values())
                for group in buckets:
                    m=metrics[(name,group)]
                    m.update(pages=1,p_sum=p,r_sum=r,f1_sum=f,nonempty=bool(visible),
                             overlap=common,reference_tokens=sum(ref.values()),
                             output_tokens=sum(actual.values()),output_documents=n,
                             zero_overlap_nonempty=bool(visible) and bool(ref) and not common)
                    if name=="semantic" and kind is not None:
                        m["known_primary_pages"]+=1
                        m["exact_primary_type"]+=typ==kind or (kind=="forum" and typ=="discussion")
            for group in buckets:
                deltas[group][domain].append(scores[1]-scores[0])
    for (name,group),m in sorted(metrics.items()):
        n=m["pages"]
        yield {"tool":name,"group":group,**m,
               "macro_precision":m["p_sum"]/n,"macro_recall":m["r_sum"]/n,
               "macro_f1":m["f1_sum"]/n,
               "micro_f1":2*m["overlap"]/max(1,m["reference_tokens"]+m["output_tokens"])}
    for group,domains in sorted(deltas.items()):
        values=[x for v in domains.values() for x in v]
        yield {"group":group,"paired":True,"pages":len(values),"domains":len(domains),
               "delta_macro_f1":sum(values)/len(values),"cluster_bootstrap_95":bootstrap(domains)}


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("manifest",type=Path);p.add_argument("legacy");p.add_argument("candidate")
    p.add_argument("--partition",required=True,choices=("dev","validation","final"))
    p.add_argument("--allow-final",action="store_true")
    p.add_argument("--nonarticle-only",action="store_true")
    a=p.parse_args()
    if a.partition=="final" and not a.allow_final:p.error("explicit final admission required")
    cases=[c for c in json.loads(a.manifest.read_text()) if c.get("partition")==a.partition
           and c.get("gold") and (not a.nonarticle_only or c.get("page_type")!="article")]
    if not cases:p.error("empty evaluation cohort")
    for row in evaluate(cases,a.manifest.resolve().parent,a.legacy,a.candidate):
        print(json.dumps(row))

if __name__=="__main__":main()
