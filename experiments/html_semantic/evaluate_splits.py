#!/usr/bin/env python3
"""Aggregate semantic-document evaluation; private probe protocol, no text output.

Expected mixed manifests contain ordered documents with type, gold path,
required/forbidden literal markers and optional reply labels. Missing labels
are neither positive nor negative. The native probe returns status, documents
of {type,text,replies?}; replies are compared only where explicitly supplied.
"""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "html_main_content"))
from compare_corpus import probe, score, words

def evaluate_page(case, result, root, visible=None):
    original_docs = result.get("documents", [])
    # The independently authored manifest calls a standalone forum's
    # threaded document "discussion"; report actual subtype separately.
    docs = [dict(d, type="discussion") if case.get("page_type")=="forum"
            and d["type"]=="forum" else d for d in original_docs]
    expected = case.get("documents")
    out = Counter(pages=1)
    out["nonempty"] = bool(docs)
    out["emitted_documents"] = len(docs)
    for d in original_docs:
        out["emitted_type:"+d["type"]] += 1
    if expected is None:
        return out
    out["fully_labelled_pages"] = 1
    e = Counter(x["type"] for x in expected)
    a = Counter(x["type"] for x in docs)
    out["expected_documents"] = sum(e.values())
    out["labelled_emitted_documents"] = sum(a.values())
    out["matching_document_types"] = sum((e & a).values())
    out["exact_type_order"] = [x["type"] for x in expected] == [x["type"] for x in docs]
    # For repeated types, deterministic first-to-first matching; missing
    # documents count as empty rather than being excluded from averages.
    pending = defaultdict(list)
    for d in docs:
        pending[d["type"]].append(d)
    for target in expected:
        typ = target["type"]
        actual = pending[typ].pop(0) if pending[typ] else {}
        text = actual.get("text", "")
        visible_text = visible(text) if visible is not None else None
        if target.get("gold"):
            ref = words((root / target["gold"]).read_text())
            p,r,f = score(ref, text)
            out[f"{typ}_gold_documents"] += 1
            out[f"{typ}_p_sum"] += p
            out[f"{typ}_r_sum"] += r
            out[f"{typ}_f1_sum"] += f
            out[f"{typ}_empty"] += not bool(text)
            if visible_text is not None:
                vp,vr,vf=score(ref,visible_text)
                out[f"{typ}_visible_p_sum"]+=vp
                out[f"{typ}_visible_r_sum"]+=vr
                out[f"{typ}_visible_f1_sum"]+=vf
        for field,correct in (("required",True),("forbidden",False)):
            for marker in target.get(field, []):
                if not isinstance(marker,str) or not marker: raise ValueError("invalid marker")
                out[f"{typ}_{field}_total"] += 1
                out[f"{typ}_{field}_correct"] += bool(actual) and ((marker in text)==correct)
                if visible_text is not None:
                    out[f"{typ}_visible_{field}_correct"] += bool(actual) and ((marker in visible_text)==correct)
        if "replies" in target and (typ in ("discussion", "forum") or target["replies"]):
            out["reply_labelled_threads"] += 1
            expected_replies = target["replies"]
            actual_replies = actual.get("replies", [])
            out["expected_replies"] += len(expected_replies)
            out["reply_count_overlap"] += min(len(expected_replies),len(actual_replies))
            out["reply_count_exact"] += bool(actual) and len(expected_replies)==len(actual_replies)
            # Compare source-order parent relationships, not arbitrary IDs.
            # A reply must refer to an earlier, uniquely identified reply.
            def topology(rows):
                ids = {}
                parents = []
                for i, row in enumerate(rows):
                    rid = row.get("id")
                    parent = row.get("parent_id")
                    if rid is None or rid in ids or (parent is not None and parent not in ids):
                        return None
                    parents.append(None if parent is None else ids[parent])
                    ids[rid] = i
                return parents
            expected_topology = topology(expected_replies)
            if expected_topology is None:
                raise ValueError("invalid expected reply topology")
            actual_topology = topology(actual_replies)
            out["reply_topology_invalid"] += actual_topology is None
            out["reply_topology_exact"] += bool(actual) and expected_topology == actual_topology
            for i, ex in enumerate(expected_replies):
                ac = actual_replies[i] if i < len(actual_replies) else {}
                for k in ("author","timestamp"):
                    if k in ex and ex[k] is not None:
                        out[f"reply_{k}_expected"]+=1
                        out[f"reply_{k}_exact"]+=ex[k]==ac.get(k)
                if ex.get("text"):
                    out["reply_text_expected"] += 1
                    _,_,f = score(words(ex["text"]), ac.get("text",""))
                    out["reply_text_f1_sum"] += f
    return out

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("manifest",type=Path)
    p.add_argument("--probe",action="append",nargs=2,required=True,metavar=("NAME","BINARY"))
    p.add_argument("--partition",choices=("dev","validation","final"),required=True)
    p.add_argument("--allow-final",action="store_true",help="Explicit frozen final campaign only")
    p.add_argument("--visible-markdown",action="append",default=[],metavar="PROBE_NAME",
                   help="Additional visible-text channel for named Markdown probes; retain raw metrics")
    a=p.parse_args()
    if a.partition=="final" and not a.allow_final:p.error("final reserve requires explicit admission")
    cases=[c for c in json.loads(a.manifest.read_text()) if c.get("partition")==a.partition]
    if not cases:p.error("empty partition")
    root=a.manifest.resolve().parent
    for name,binary in a.probe:
        visible=None
        if name in a.visible_markdown:
            from evaluate_general_pages import visible_markdown
            visible=visible_markdown
        totals=defaultdict(Counter)
        for start in range(0,len(cases),32):
            batch=cases[start:start+32]
            results,_=probe([binary],[root/c["path"] for c in batch])
            for case,result in zip(batch,results):
                metrics=evaluate_page(case,result,root,visible)
                for group in ("all","type:"+str(case.get("page_type")),"lang:"+str(case.get("language"))):
                    totals[group].update(metrics)
        for group,metrics in sorted(totals.items()):
            result=dict(metrics)
            for typ in ("article","discussion","forum","other","documentation","listing"):
                n=metrics[f"{typ}_gold_documents"]
                if n:
                    for m in ("p","r","f1"):
                        result[f"{typ}_macro_{m}"]=metrics[f"{typ}_{m}_sum"]/n
                        if visible is not None:
                            result[f"{typ}_visible_macro_{m}"]=metrics[f"{typ}_visible_{m}_sum"]/n
            print(json.dumps({"tool":name,"group":group,"partition":a.partition,**result}))
if __name__=="__main__":main()
