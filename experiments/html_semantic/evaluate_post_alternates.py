"""Aggregate-only dev alternate ablation. Never read held-out partitions."""
import argparse
import hashlib
import json
from collections import Counter
from pathlib import Path
import subprocess
from evaluate_ownership_evidence import metrics

OLD = ["--generalize-declared-controls", "--generalize-structured-bodies"]
MODES = {"base": OLD, "lexical": OLD+["--corroborate-markup"],
         "ui": OLD+["--generalize-ui-controls"],
         "both": OLD+["--corroborate-markup","--generalize-ui-controls"]}


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run(probe, flags, paths):
    try:
        result = subprocess.run([str(probe), *flags, *map(str,paths)],
                                capture_output=True, check=True, timeout=180)
        rows = [json.loads(line) for line in result.stdout.splitlines()]
    except (OSError, subprocess.SubprocessError, ValueError):
        raise RuntimeError("Private native diagnostic failed") from None
    if len(rows) != len(paths):
        raise ValueError("Native row count mismatch")
    return result.stdout, rows


def campaign(manifest, prior, candidate, language=None):
    rows=json.loads(manifest.read_bytes())
    if not isinstance(rows,list):
        raise ValueError("Manifest must be a row list")
    if not rows or any(r.get("partition",r.get("split")) not in ("dev","development") for r in rows):
        raise ValueError("Only development inputs permitted")
    rows=[r for r in rows if not language or r.get("language")==language]
    paths=[manifest.parent/r["path"] for r in rows]
    if not rows or any(digest(p)!=r["sha256"] for p,r in zip(paths,rows)):
        raise ValueError("Source integrity mismatch or empty selection")
    out={"manifest_sha256":digest(manifest),"prior_probe_sha256":digest(prior),
         "candidate_probe_sha256":digest(candidate),"pages":len(rows),
         "parity":{}, "modes":{}}
    for flags in ([],OLD[:1],OLD[1:],OLD):
        out["parity"][" ".join(flags) or "none"]=run(prior,flags,paths)[0]==run(candidate,flags,paths)[0]
    for mode,flags in MODES.items():
        scores=Counter()
        _, observed=run(candidate,flags,paths)
        for source,obs in zip(rows,observed):
            records=obs.get("representations",[])
            scores["emitted"]+=len(records)
            scores["witness_spans"]+=sum(p.get("witnessNode") is not None
                for r in records for p in r.get("paragraphSpans",[]))
            ui=[r for r in records if r.get("sourceControlEvidence")=="declaredUiControl"]
            scores["ui_records"]+=len(ui)
            scores["ui_physical_owner"]+=sum(r.get("sourceArticleRoot") is not None for r in ui)
            scores["ui_protected_route"]+=sum(bool(r.get("protectedRoutingEligible")) for r in ui)
            scores["decoded_records"]+=sum(r.get("comparisonMethod")=="decodedSerializedText" for r in records)
            if "alternate_representations" in source:
                scores["labelled_pages"]+=1
                m=metrics({"alternate_representations":source["alternate_representations"]},
                          {"documents":[{"type":"article","alternate-representations:v1":obs}]})
                scores.update({k:v for k,v in m.items() if k.startswith("alternate_")})
        out["modes"][mode]=dict(scores)
    return out


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    for name in ("manifest","prior","candidate"):p.add_argument(name,type=Path)
    p.add_argument("--language")
    print(json.dumps(campaign(**vars(p.parse_args())),sort_keys=True))
