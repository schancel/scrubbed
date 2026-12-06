#!/usr/bin/env python3
"""Matched development-only native duplicate-tie/list experiment (never admit final).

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
from run_followup_final import article_metrics, aggregate_article, paired_article, score, words
from run_parallel_final import structures
from evaluate_structural_alignment import metrics as structure_metrics
from evaluate_general_pages import visible_markdown

MODES = ("baseline", "tie", "list", "trafilatura")

def join_neutral(text: str) -> str:
    # Secondary score only; removing join controls changes visual/linguistic
    # meaning and must not conceal original source fidelity.
    return text.replace("\u200c", "").replace("\u200d", "")

def source_metrics(case, row, root):
    m=article_metrics(case,row,root,case)
    # This probe has no metadata channel. Do not misreport missing fields.
    for k in tuple(m):
        if k.startswith("metadata_"): del m[k]
    gold=(root/case["gold"]).read_text(encoding="utf8")
    p,r,f=score(words(join_neutral(gold)),join_neutral(visible_markdown(row.get("text",""))))
    m.update(join_neutral_p_sum=p,join_neutral_r_sum=r,join_neutral_f1_sum=f)
    s=structures(case)
    if s:
        m.update(structure_metrics(s,row.get("text","")))
    return m

def evaluate(manifest: Path, probe: Path, label: str, modes: list[str], language: str|None = None, article_labels: bool = False, historical: bool = False):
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
    if any(c.get("partition")!="dev" and not (
        historical and c.get("partition") in (None, "validation") and
        c.get("split")=="heldout" and c.get("original_split","dev")=="dev")
        for c in cases):
        raise ValueError("fresh validation remains with corpus coordinator")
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
        competitor=mode=="trafilatura"
        if competitor:
            import trafilatura
        allrows=collections.defaultdict(list)
        counts=collections.Counter()
        for start in range(0,len(cases),24):
            batch=cases[start:start+24]
            if competitor:
                rows=[]
                for c in batch:
                    try: text=trafilatura.extract((root/c["path"]).read_bytes().decode("utf8"),
                                                 include_comments=False) or ""
                    except (ValueError,TypeError,UnicodeError): text=""
                    rows.append(dict(text=text,selected=False))
            else:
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
                if competitor:
                    gold=(root/c["gold"]).read_text(encoding="utf8")
                    ref,out=words(gold),words(r["text"])
                    p,rec,f=score(ref,r["text"])
                    jp,jr,jf=score(words(join_neutral(gold)),join_neutral(r["text"]))
                    m=collections.Counter(pages=1,p_sum=p,r_sum=rec,f1_sum=f,
                        reference_tokens=sum(ref.values()),output_tokens=sum(out.values()),
                        overlap=sum((ref&out).values()),nonempty=bool(out),
                        join_neutral_p_sum=jp,join_neutral_r_sum=jr,join_neutral_f1_sum=jf)
                else: m=source_metrics(c,r,root)
                for ch in channels:
                    allrows[ch].append((family,m));counts[ch]+=bool(r["selected"])
        result[mode]=allrows
        for ch,rows in allrows.items():
            a=aggregate_article(rows)
            for key in ("p","r","f1"):
                a["join_neutral_macro_"+dict(p="precision",r="recall",f1="f1")[key]]=a["join_neutral_"+key+"_sum"]/a["pages"]
            yield dict(cohort=label,manifest_sha256=manifest_hash,mode=("trafilatura-"+trafilatura.__version__ if competitor else mode),
                slice=ch,families=len({f for f,_ in rows}),selected=counts[ch],**a)
    for candidate,baseline in (("tie","baseline"),("list","baseline")):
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
    parser.add_argument("--historical",action="store_true")
    args=parser.parse_args()
    modes=args.modes.split(",")
    if not set(modes)<=(set(MODES)|{"trafilatura"}):raise ValueError("unknown modes")
    for row in evaluate(args.manifest,args.probe,args.label,modes,args.language,args.article_labels,args.historical):
        print(json.dumps(row,sort_keys=True,separators=(",",":")))

if __name__=="__main__":main()
