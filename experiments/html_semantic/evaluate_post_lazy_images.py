#!/usr/bin/env python3
"""Match exact source-evidence and actual selected Markdown images; dev only."""
from __future__ import annotations
import argparse, collections, hashlib, json, re
from pathlib import Path
from diagnose_post_structure import FULL_OPTIONS
from evaluate_selected_table_repair import native
from run_followup_final import article_primary

def evaluate(manifest, baseline, candidate, expected):
    raw=manifest.read_bytes()
    if hashlib.sha256(raw).hexdigest()!=expected: raise ValueError("manifest digest mismatch")
    cases=json.loads(raw)
    if not cases or any(c.get("partition")!="dev" for c in cases): raise ValueError("non-dev input")
    totals=collections.Counter()
    for at in range(0,len(cases),8):
        batch=cases[at:at+8]
        old=native(baseline,FULL_OPTIONS,batch,manifest.parent)
        new=native(candidate,{**FULL_OPTIONS,"recover-source-lazy-images":True},batch,manifest.parent)
        for c,a,b in zip(batch,old,new):
            prior,_=article_primary(a); actual,_=article_primary(b)
            gold=collections.Counter((i["raw_src"],i["meaningful_src"]) for i in c["structure"].get("meaningful_lazy_images",[]))
            evidence=actual.get("ownership-region:v1") or {}
            refs=evidence.get("lazyImageReferences",[])
            found=collections.Counter((i["placeholder"],i["target"]) for i in refs)
            # The native output is actual Markdown. This narrow target grammar
            # deliberately abstains from links, literal URL text and encoded URIs.
            links=collections.Counter(x or y for x,y in re.findall(r'!\[[^\]\n]*\]\((?:<([^<>\s]+)>|([^()\s]+))\)',actual["text"]))
            matched=gold&found
            totals.update(pages=1,positive_pages=bool(gold),selected_positive_pages=bool(matched),
                expected=sum(gold.values()),projected=len(refs),source_exact=sum(matched.values()),
                markdown_exact=sum(min(n,links[url]) for (_,url),n in matched.items()),
                unexpected=sum((found-gold).values()),changed_pages=prior["text"]!=actual["text"],
                prior_exact_markdown=sum(min(n, len(re.findall(r'!\[[^\]\n]*\]\((?:<'+re.escape(url)+r'>|'+re.escape(url)+r')\)',prior["text"]))) for (_,url),n in gold.items()))
            # No unsupported extra evidence fields or source ordinal drift.
            old_evidence=prior.get("ownership-region:v1") or {}
            assert old_evidence=={k:v for k,v in evidence.items() if k!="lazyImageReferences"}
    return dict(totals)

if __name__=="__main__":
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("manifest",type=Path); ap.add_argument("--expected-sha256",required=True)
    ap.add_argument("--baseline",type=Path,required=True); ap.add_argument("--candidate",type=Path,required=True)
    a=ap.parse_args()
    try: print(json.dumps(evaluate(a.manifest,a.baseline,a.candidate,a.expected_sha256),sort_keys=True))
    except Exception: raise SystemExit("private comparison failed; details withheld") from None
