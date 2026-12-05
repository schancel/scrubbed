#!/usr/bin/env python3
"""Compare only native feature analysis on the fixed development manifest."""
import argparse
import hashlib
import json
from pathlib import Path
import random
import statistics
import subprocess


def run(binary, manifest, baseline_feature=None, candidate_feature=None, selector=False, sample=None):
    raw = manifest.read_bytes()
    cases = json.loads(raw)
    if not cases or any(case.get("partition") != "dev" for case in cases):
        raise ValueError("development partition only")
    if bool(baseline_feature) != bool(candidate_feature):
        raise ValueError("both full-vector parity probes required")
    if sample is not None:
        if not 1 <= sample <= len(cases):
            raise ValueError("sample size out of bounds")
        cases = random.Random(20261205).sample(cases, sample)
    samples = []
    for start in range(0, len(cases), 32):
        paths = [str(manifest.parent / c["path"]) for c in cases[start:start+32]]
        output = subprocess.check_output([binary, *paths], timeout=120)
        rows = [json.loads(line) for line in output.splitlines()]
        if len(rows) != len(paths):
            raise ValueError("probe count mismatch")
        if baseline_feature:
            before = subprocess.check_output([baseline_feature, *paths], timeout=120)
            after = subprocess.check_output([candidate_feature, *paths], timeout=120)
            if before != after:
                raise ValueError("full feature schema parity failed")
        samples.extend(rows)
    accepted = [r for r in samples if r["status"] == "ok"]
    def stats(rows):
        result = {}
        for k in ("full_ns", "facts_ns"):
            v = sorted(r[k] for r in rows)
            result[k] = {"p50": statistics.median(v),
                         "p95": v[(len(v)*95-1)//100]}
        return result
    return {"manifest_sha256": hashlib.sha256(raw).hexdigest(),
            "attempted": len(samples), "accepted": len(accepted),
            "comparison": "selector" if selector else "facts",
            "selector_result_parity" if selector else "facts_byte_and_field_parity": True,
            "full_feature_vector_parity": bool(baseline_feature),
            "all": stats(accepted),
            "node_buckets": {
                f"{lo}-{hi}": {"pages": len(bucket), **stats(bucket)}
                for lo, hi in ((0,100), (101,1000), (1001,10000), (10001,65536))
                if (bucket := [r for r in accepted if lo <= r["nodes"] <= hi])
            }}


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--probe", required=True)
    p.add_argument("--dev", type=Path, required=True)
    p.add_argument("--baseline-feature")
    p.add_argument("--candidate-feature")
    p.add_argument("--selector", action="store_true", help="probe was compiled with SemanticSelectorBenchmark")
    p.add_argument("--sample", type=int, help="seeded subset of development manifest")
    a = p.parse_args()
    print(json.dumps(run(a.probe, a.dev, a.baseline_feature, a.candidate_feature,
                         a.selector, a.sample), indent=2))
