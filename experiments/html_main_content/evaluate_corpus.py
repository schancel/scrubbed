#!/usr/bin/env python3
"""Offline corpus evaluator; never prints article text or commits private snapshots.

Manifest is JSON array of {path, split, gold?}, paths relative to manifest.
Gold is optional reference text file path. Split is dev or heldout.
Report token multiset precision/recall (not an order/structure metric).
"""
import argparse
from collections import Counter
import json
from pathlib import Path
import re
import subprocess

def tokens(text):
    return Counter(re.findall(r"\w+", text.casefold(), flags=re.UNICODE))

def evaluate(binary, cases, root):
    rows = []
    for start in range(0, len(cases), 64):
        rows.extend(subprocess.run([str(binary), *[str(root / c["path"]) for c in cases[start:start+64]]],
                          check=True, capture_output=True, text=True, timeout=120).stdout.rstrip("\n").split("\n"))
    if len(rows) != len(cases):
        raise ValueError("probe output count mismatch")
    return [json.loads(row) for row in rows]

def main():
    p = argparse.ArgumentParser()
    p.add_argument("baseline", type=Path)
    p.add_argument("candidate", type=Path)
    p.add_argument("manifest", type=Path)
    args = p.parse_args()
    cases = json.loads(args.manifest.read_text())
    root = args.manifest.resolve().parent
    if not cases or any(c["split"] not in ("dev", "heldout") for c in cases):
        raise ValueError("nonempty manifest with dev/heldout split required")
    before = evaluate(args.baseline.resolve(), cases, root)
    after = evaluate(args.candidate.resolve(), cases, root)
    for split in ("dev", "heldout"):
        indices = [i for i,c in enumerate(cases) if c["split"] == split]
        results = {"split":split,"pages":len(indices),"changed":sum(before[i]!=after[i] for i in indices)}
        for label, rows in (("baseline",before),("candidate",after)):
            precision, recall = [], []
            for i in indices:
                if "gold" not in cases[i]: continue
                gold = tokens((root / cases[i]["gold"]).read_text())
                output = tokens(rows[i]["text"])
                overlap = sum((gold & output).values())
                precision.append(overlap / max(1,sum(output.values())))
                recall.append(overlap / max(1,sum(gold.values())))
            results[label] = {"selected":sum(rows[i]["status"] in ("selected","selectedStructuredData") for i in indices),
                              "gold_pages":len(precision),
                              "macro_precision":sum(precision)/len(precision) if precision else None,
                              "macro_recall":sum(recall)/len(recall) if recall else None}
        print(json.dumps(results))
if __name__ == "__main__":
    main()
