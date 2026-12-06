"""Aggregate-only source-annotated alternate evidence comparison.

Never open a fresh final reserve from this lane. The single previously
consumed holdout may be replayed only as historical regression, pinned by
the published manifest hash. Outputs contain no per-page rows or raw text.
"""
import argparse
import hashlib
import json
from collections import Counter, defaultdict
from pathlib import Path
import subprocess

from evaluate_ownership_evidence import metrics

CONSUMED_HISTORICAL_MANIFEST = "e25a6b15b3d5df16f54caaf01ab294171f9cd5b5017a72387bd13ea601a80acb"


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def campaign(manifest, probe, enable=False, allow_consumed=False):
    manifest_hash = digest(manifest)
    rows = json.loads(manifest.read_bytes())
    if not rows or any(r.get("partition") not in
                       ("dev", "development", "validation", "val") for r in rows):
        if not allow_consumed or manifest_hash != CONSUMED_HISTORICAL_MANIFEST:
            raise ValueError("Fresh/final inputs are not authorized for this diagnostic")
    inputs = [manifest.parent / r["path"] for r in rows]
    if any(digest(path) != row["sha256"] for path, row in zip(inputs, rows)):
        raise ValueError("Source integrity mismatch")
    try:
        result = subprocess.run([str(probe), *(["--generalize-declared-controls"] if enable else []),
                                 *map(str, inputs)], capture_output=True, check=True, timeout=180)
        observations = [json.loads(line) for line in result.stdout.splitlines()]
    except (OSError, subprocess.SubprocessError, ValueError):
        raise RuntimeError("Private native diagnostic failed") from None
    if len(observations) != len(rows):
        raise ValueError("Native row count mismatch")
    sums = Counter()
    by_family = defaultdict(Counter)
    for row, obs in zip(rows, observations):
        labelled = "alternate_representations" in row
        current = Counter(documents=1, labelled_documents=labelled,
                          unknown_documents=not labelled, abstention=bool(obs.get("status")))
        if labelled:
            records = obs.get("representations", [])
            score = metrics({"alternate_representations":row["alternate_representations"]},
                            {"documents":[{"type":"article", "alternate-representations:v1":obs}]
                             if not obs.get("status") else []})
            current.update({k:v for k,v in score.items() if k.startswith("alternate")})
            current["plain_records"] += sum(r.get("payloadFormat") == "plainText" for r in records)
            current["declared_owner_records"] += sum(
                r.get("sourceOwnerEvidence") == "declaredPostIdentifier" and r.get("sourceArticleRoot") is not None
                for r in records)
        sums.update(current)
        by_family[row.get("publisher_family", "unknown")].update(current)
    return {"manifest_sha256":manifest_hash, "probe_sha256":digest(probe),
            "generalize":enable, "counts":dict(sums),
            "family_strata":[dict(v) for _,v in sorted(by_family.items())]}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("probe", type=Path)
    parser.add_argument("--enable", action="store_true")
    parser.add_argument("--consumed-history", action="store_true")
    args=parser.parse_args()
    print(json.dumps(campaign(args.manifest,args.probe,args.enable,args.consumed_history),sort_keys=True))
