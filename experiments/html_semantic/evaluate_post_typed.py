"""Development-only typed alternate prototype comparison, aggregate output."""
import argparse
import json
from pathlib import Path
from collections import Counter
from evaluate_post_alternates import run, digest, MODES
from evaluate_ownership_evidence import payload_text
from evaluate_partial_replies import norm

def compare(manifest, baseline, candidate, language=None):
    rows=json.loads(manifest.read_bytes())
    if not rows or any(r.get("partition",r.get("split")) not in ("dev","development") for r in rows):
        raise ValueError("Only development sources permitted")
    rows=[r for r in rows if language is None or r.get("language")==language]
    paths=[manifest.parent/r["path"] for r in rows]
    if not rows or any(digest(p)!=r["sha256"] for p,r in zip(paths,rows)):
        raise ValueError("Empty selection or source integrity mismatch")
    flags=MODES["both"]
    prior, base=run(baseline,flags,paths)
    off,_=run(candidate,flags,paths)
    _, on=run(candidate,[*flags,"--corroborate-typed-blocks"],paths)
    counts=Counter()
    for source,before,after in zip(rows,base,on):
        for r in after.get("representations",[]):
            spans=r.pop("typedTextSpans",[])
            if not spans:continue
            counts["records_with_typed_spans"]+=1
            raw=r["payload"].encode()
            gold=[g for g in source.get("alternate_representations",[]) if g.get("source_payload")==r["payload"]]
            known=Counter(norm(t) for g in gold for t in g.get("source_text","").split("\n\n") if norm(t))
            residual=Counter(norm(t) for g in gold for t in g.get("residual_paragraphs",[]) if norm(t))
            independently_corroborated=known-residual
            last=0
            for span in spans:
                start,end=span["begin"],span["end"]
                if not last<=start<end<=len(raw):raise ValueError("Invalid typed span")
                last=end
                text=payload_text(raw[start:end].decode("utf-8"))
                counts["typed_spans"]+=1
                counts["source_"+span["sourceBlockKind"]]+=1
                counts["payload_"+span["payloadBlockKind"]]+=1
                if residual[text]:counts["known_residual_conflicts"]+=1
                elif independently_corroborated[text]:counts["known_corroborated"]+=1
                else:counts["unlabelled_typed_text"]+=1
        if before!=after:raise ValueError("Non-additive wire change")
    return {"manifest_sha256":digest(manifest),"baseline_probe_sha256":digest(baseline),
            "candidate_probe_sha256":digest(candidate),"pages":len(rows),"disabled_parity":prior==off,
            "stripped_wire_parity":True,"counts":dict(counts)}

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    for name in ("manifest","baseline","candidate"):p.add_argument(name,type=Path)
    p.add_argument("--language")
    print(json.dumps(compare(**vars(p.parse_args())),sort_keys=True))
