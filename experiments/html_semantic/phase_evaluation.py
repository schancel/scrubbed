#!/usr/bin/env python3
"""Same-input interleaved native phase benchmark; output aggregate only."""
import argparse
from collections import Counter, defaultdict
import json
import math
from pathlib import Path
import statistics
import subprocess

PHASES = ("parse_ns", "features_ns", "inference_ns", "select_ns", "render_ns")
FIELDS = PHASES + ("total_ns", "gc_bytes")
MODES = ("legacy", "semantic", "model")


def evaluate(cases, root, binary, repetitions):
    samples = defaultdict(list)
    status = defaultdict(Counter)
    for repeat in range(repetitions):
        for start in range(0, len(cases), 32):
            batch = cases[start:start+32]
            paths = [root / c["path"] for c in batch]
            shift = (repeat + start // 32) % len(MODES)
            for mode in MODES[shift:] + MODES[:shift]:
                run = subprocess.run([str(binary), mode, *map(str, paths)],
                                     capture_output=True, text=True, check=True, timeout=180)
                rows = [json.loads(line) for line in run.stdout.splitlines()]
                if len(rows) != len(paths):
                    raise ValueError("phase probe row count mismatch")
                for path, row in zip(paths, rows):
                    if row["mode"] != mode:
                        raise ValueError("phase probe mode mismatch")
                    row["total_ns"] = sum(row[k] for k in PHASES)
                    size = path.stat().st_size
                    bucket = "<64KiB" if size < 65536 else "<1MiB" if size < 1048576 else ">=1MiB"
                    for group in ("all", bucket):
                        status[(mode, group)][row["status"]] += 1
                        samples[(mode, group)].append(row)
    for (mode, group), rows in sorted(samples.items()):
        result = {"mode":mode, "group":group, "observations":len(rows),
                  "pages":len(rows)//repetitions, "status":dict(status[(mode,group)])}
        for key in FIELDS:
            values = sorted(r[key] for r in rows)
            result[key] = {"p50":statistics.median(values),
                           "p95":values[math.ceil(.95*len(values))-1],
                           "sum":sum(values)}
        yield result


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("manifest", type=Path)
    p.add_argument("binary", type=Path)
    p.add_argument("--partition", choices=("dev","validation","final"), required=True)
    p.add_argument("--allow-final", action="store_true")
    p.add_argument("--stride", type=int, default=1)
    p.add_argument("--repetitions", type=int, default=3)
    a=p.parse_args()
    if a.partition=="final" and not a.allow_final:
        p.error("final reserve requires explicit admission")
    if a.stride<1 or not 2<=a.repetitions<=10:
        p.error("positive stride; repetitions 2..10")
    cases=[c for c in json.loads(a.manifest.read_text()) if c.get("partition")==a.partition][::a.stride]
    if not cases:
        p.error("empty partition")
    for row in evaluate(cases,a.manifest.resolve().parent,a.binary.resolve(),a.repetitions):
        print(json.dumps(row))

if __name__=="__main__":
    main()
