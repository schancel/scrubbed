#!/usr/bin/env python3
"""Development-only allocator comparison: aggregate numbers, no path/text output."""
import argparse
import hashlib
import json
import math
from pathlib import Path
import platform
import random
import re
import statistics
import subprocess

MODES = ("append", "exact", "arena", "growfresh", "growreuse")
BUCKETS = (16 * 1024, 64 * 1024, 256 * 1024, 1024 * 1024, math.inf)


def choose_inputs(manifest, per_bucket):
    cases = json.loads(manifest.read_text())
    if not cases or any(x.get("split") != "dev" for x in cases):
        raise ValueError("only nonempty development manifests are accepted")
    groups = [[] for _ in BUCKETS]
    seen = set()
    for case in cases:
        path = (manifest.parent / case["path"]).resolve()
        if path in seen:
            continue
        seen.add(path)
        size = path.stat().st_size
        bucket = next(i for i, upper in enumerate(BUCKETS) if size < upper)
        groups[bucket].append(path)
    rng = random.Random(20261205)
    selected = [
        path
        for group in groups
        for path in rng.sample(group, min(per_bucket, len(group)))
    ]
    rng.shuffle(selected)
    return selected, [min(per_bucket, len(group)) for group in groups]


def run(binary, mode, workers, documents, inputs):
    system = platform.system()
    time_flag = "-l" if system == "Darwin" else "-v"
    args = ["/usr/bin/time", time_flag, str(binary), mode, str(workers),
            str(documents), *map(str, inputs)]
    result = subprocess.run(args, capture_output=True, text=True, check=True)
    fields = {}
    for field in result.stdout.strip().split():
        key, value = field.split("=", 1)
        fields[key] = value if key == "mode" else int(value)
    if system == "Darwin":
        match = re.search(r"(\d+)\s+maximum resident set size", result.stderr)
        factor = 1
    else:
        match = re.search(r"Maximum resident set size \(kbytes\):\s*(\d+)", result.stderr)
        factor = 1024
    if not match:
        raise RuntimeError("peak RSS unavailable")
    fields["peak_rss_bytes"] = int(match[1]) * factor
    return fields


def compare(binary, inputs, workers, documents, repeats):
    rows = []
    # Rotate mode order in fresh subprocesses so thermal/cache state does not
    # systematically favor a single policy.
    for repeat in range(repeats):
        modes = MODES[repeat % len(MODES):] + MODES[:repeat % len(MODES)]
        for mode in modes:
            row = run(binary, mode, workers, documents, inputs)
            row["repeat"] = repeat
            rows.append(row)
    identities = {(r["valid"], r["invalid"], r["digest"]) for r in rows}
    if len(identities) != 1:
        raise RuntimeError("policy output parity failed")
    for row in rows:
        print(json.dumps({"type": "trial", **row}))
    for mode in MODES:
        values = [r for r in rows if r["mode"] == mode]
        metrics = {key: statistics.median(r[key] for r in values)
                   for key in values[0] if key not in ("mode", "repeat", "digest")}
        print(json.dumps({"type": "median", "mode": mode, **metrics}))


def main():
    p = argparse.ArgumentParser()
    p.add_argument("probe", type=Path)
    p.add_argument("manifest", type=Path)
    p.add_argument("--per-bucket", type=int, default=12)
    p.add_argument("--workers", type=int, default=4)
    p.add_argument("--documents", type=int, default=400)
    p.add_argument("--repeats", type=int, default=3)
    args = p.parse_args()
    if not (1 <= args.per_bucket <= 32 and 1 <= args.workers <= 16
            and 1 <= args.documents <= 100000 and 1 <= args.repeats <= 10):
        p.error("workload limits exceeded")
    inputs, counts = choose_inputs(args.manifest.resolve(), args.per_bucket)
    identity = hashlib.sha256()
    for path in inputs:
        identity.update(hashlib.sha256(path.read_bytes()).digest())
    print(json.dumps({"type": "workload", "ordered_input_sha256": identity.hexdigest(),
                      "manifest_sha256": hashlib.sha256(args.manifest.read_bytes()).hexdigest(),
                      "size_bucket_counts": counts,
                      "unique_inputs": len(inputs), "workers": args.workers,
                      "documents_per_worker": args.documents, "repeats": args.repeats}))
    compare(args.probe.resolve(), inputs, args.workers, args.documents, args.repeats)


if __name__ == "__main__":
    main()
