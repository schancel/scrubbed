#!/usr/bin/env python3
"""Audit independently selected real development replies, not whole threads.

Only source-evidenced annotations are scored. Unannotated replies are not
false positives, unknown parent/author/date are not negative labels, and
partial body gold cannot establish complete discussion precision or recall.
"""
import argparse
from collections import Counter
import json
from pathlib import Path
import sys
import unicodedata
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"html_main_content"))
from compare_corpus import probe,score,words


def norm(text):
    return " ".join(unicodedata.normalize("NFC",text or "").split())


def match_replies(expected,actual):
    # Body match only; metadata cannot choose the assignment used to score it.
    edges=[]
    for i,e in enumerate(expected):
        for j,a in enumerate(actual):
            quality=score(words(e.get("text","")),a.get("text",""))[2]
            exact=bool(norm(e.get("text"))) and norm(e.get("text"))==norm(a.get("text"))
            if quality>0:
                edges.append((exact,quality,i,j))
    assigned={}
    used=set()
    for exact,quality,i,j in sorted(edges,key=lambda x:(-x[0],-x[1],x[2],x[3])):
        if i not in assigned and j not in used:
            assigned[i]=(j,quality,exact)
            used.add(j)
    return assigned


def metrics(case,row,root,visible=None):
    out=Counter(pages=1)
    docs=row.get("documents",[])
    out["nonempty"]=bool(docs)
    out["emitted_documents"]=len(docs)
    discussion=[d for d in docs if d["type"] in ("discussion","forum")]
    article=[d for d in docs if d["type"]=="article" or d.get("selection")=="compatibility-fallback"]
    for target in case["documents"]:
        typ=target["type"]
        picks=discussion if typ=="discussion" else article
        text="\n".join(d["text"] for d in picks)
        visible_text="\n".join(visible(d["text"]) for d in picks) if visible else None
        out[typ+"_labelled_regions"]+=1
        out[typ+"_region_detected"]+=bool(picks)
        for marker in target.get("required",[]):
            out[typ+"_required_total"]+=1
            out[typ+"_required_correct"]+=bool(picks) and norm(marker) in norm(text)
            if visible_text is not None:
                out[typ+"_visible_required_correct"]+=bool(picks) and norm(marker) in norm(visible_text)
        for marker in target.get("forbidden",[]):
            out[typ+"_forbidden_total"]+=1
            out[typ+"_forbidden_correct"]+=bool(picks) and norm(marker) not in norm(text)
            if visible_text is not None:
                out[typ+"_visible_forbidden_correct"]+=bool(picks) and norm(marker) not in norm(visible_text)
        basis=target.get("gold_basis","")
        if basis.startswith("supplied independent"):
            # Primary-reference gold describes a single primary document,
            # not arbitrary concatenation of extra candidate regions.
            primary=picks[0]["text"] if picks else ""
            ref=words((root/target["gold"]).read_text())
            _,_,f=score(ref,primary)
            out[typ+"_whole_reference_pages"]+=1
            out[typ+"_whole_reference_f1_sum"]+=f
            if visible is not None:
                _,_,vf=score(ref,visible(primary))
                out[typ+"_visible_whole_reference_f1_sum"]+=vf
        if "replies" not in target:
            continue
        expected=target["replies"]
        actual=[]
        for thread_index,d in enumerate(picks):
            replies=d.get("replies",[])
            seen=set()
            valid=True
            for reply in replies:
                rid=reply.get("id")
                parent=reply.get("parent_id")
                if rid is None or rid in seen or (parent is not None and parent not in seen):
                    valid=False
                seen.add(rid)
            out["invalid_actual_thread_topology"]+=not valid
            for reply in replies:
                actual.append({**reply,"id":(thread_index,reply.get("id")),
                    "_valid_topology":valid,
                    "parent_id":None if reply.get("parent_id") is None else (thread_index,reply["parent_id"])})
        out["audited_expected_replies"]+=len(expected)
        out["actual_reply_records"]+=len(actual)
        assigned=match_replies(expected,actual)
        # Weak shared vocabulary can support an overlap diagnostic but not
        # independently identify a reply for author/date/topology scoring.
        strong={i:entry for i,entry in assigned.items() if entry[2] or entry[1]>=.5}
        id_map={expected[i]["id"]:actual[j]["id"] for i,(j,_,_) in strong.items()
                if actual[j]["_valid_topology"]}
        for i,e in enumerate(expected):
            entry=assigned.get(i)
            identified=strong.get(i)
            a=actual[identified[0]] if identified else {}
            out["audited_body_f1_sum"]+=entry[1] if entry else 0
            out["audited_body_exact"]+=bool(entry and entry[2])
            out["audited_body_matched"]+=bool(entry)
            out["audited_body_identified"]+=bool(identified)
            for key in ("author","timestamp"):
                if e.get(key+"_known"):
                    out[key+"_known"]+=1
                    out[key+"_exact"]+=bool(identified) and norm(e.get(key))==norm(a.get(key))
            if e.get("parent_known"):
                out["parent_known"]+=1
                parent=e.get("parent_id")
                if parent is not None:
                    out["nested_parent_known"]+=1
                good=bool(identified) and a.get("_valid_topology",False) and ((parent is None and a.get("parent_id") is None) or
                    (parent is not None and parent in id_map and a.get("parent_id")==id_map[parent]))
                out["parent_exact"]+=good
                if parent is not None:out["nested_parent_exact"]+=good
    return out


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("manifest",type=Path)
    p.add_argument("--probe",action="append",nargs=2,required=True)
    p.add_argument("--visible-markdown",action="append",default=[])
    a=p.parse_args()
    cases=json.loads(a.manifest.read_text())
    if not cases or any(c.get("partition")!="dev" for c in cases):
        p.error("partial manually inspected development evidence only")
    root=a.manifest.resolve().parent
    for name,binary in a.probe:
        totals=Counter()
        visible=None
        if name in a.visible_markdown:
            from evaluate_general_pages import visible_markdown
            visible=visible_markdown
        for s in range(0,len(cases),32):
            batch=cases[s:s+32]
            rows,_=probe([binary],[root/c["path"] for c in batch])
            for c,row in zip(batch,rows):totals.update(metrics(c,row,root,visible))
        print(json.dumps({"tool":name,"scope":"partial-development",**totals}))

if __name__=="__main__":main()
