#!/usr/bin/env python3
"""Balanced, independently timed synthetic parquet-d flat reader/writer campaign."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import statistics
import subprocess
import sys


def invoke(cmd):
    p = subprocess.run(["/usr/bin/time", "-l", *map(str, cmd)], text=True,
                       capture_output=True, check=True)
    values = json.loads(p.stdout)
    rss = re.search(r"^\s*(\d+)\s+maximum resident set size", p.stderr, re.M)
    wall = re.search(r"^\s*([\d.]+)\s+real\b", p.stderr, re.M)
    assert rss and wall, "missing Darwin process resource metrics"
    values.update(peak_rss_bytes=int(rss[1]), process_wall_seconds=float(wall[1]))
    return values


def hash_file(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("native", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("--rows", type=int, nargs="+", default=[2000, 20000, 100000])
    parser.add_argument("--width", type=int, default=1024)
    parser.add_argument("--group-bytes", type=int, default=1048576)
    parser.add_argument("--repetitions", type=int, default=3)
    a = parser.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    reference = Path(__file__).with_name("parquet_scale_reference.py")
    result = []
    for n in a.rows:
        for profile, codec in [("repeat", "zstd"), ("entropy", "zstd"), ("entropy", "uncompressed")]:
            mode_results = {}
            hashes = {"native": set(), "arrow": set()}
            for repeat in range(a.repetitions):
                native_file = a.out / "native.parquet"
                arrow_file = a.out / "arrow.parquet"
                opts = [n, a.width, profile, a.group_bytes, codec]
                commands = {
                    "native": ([a.native, "write", native_file, *opts], native_file, {
                        "native-read-native": [a.native, "read", native_file, *opts],
                        "arrow-read-native": [sys.executable, reference, "arrow-read", native_file, *opts],
                        "duck-read-native": [sys.executable, reference, "duck-read", native_file, *opts],
                    }),
                    "arrow": ([sys.executable, reference, "write", arrow_file, *opts], arrow_file, {
                        "native-read-arrow": [a.native, "read", arrow_file, *opts],
                    }),
                }
                order = ["native", "arrow"] if repeat % 2 == 0 else ["arrow", "native"]
                for engine in order:
                    cmd, path, reads = commands[engine]
                    mode_results.setdefault(engine + "-write", []).append(invoke(cmd))
                    hashes[engine].add(hash_file(path))
                    for label, command in reads.items():
                        mode_results.setdefault(label, []).append(invoke(command))
                    path.unlink()
            assert all(len(h) == 1 for h in hashes.values()), "writer output nondeterminism"
            record = dict(rows=n, width=a.width, profile=profile, codec=codec,
                          row_group_target_bytes=a.group_bytes, repetitions=a.repetitions,
                          content_bytes=n * a.width, hashes={k: sorted(v)[0] for k, v in hashes.items()},
                          modes={})
            for mode, repeats in mode_results.items():
                assert all(r["rows"] == n for r in repeats)
                assert len({(r["bytes"], r["row_groups"]) for r in repeats}) == 1
                record["modes"][mode] = dict(
                    file_bytes=repeats[0]["bytes"], row_groups=repeats[0]["row_groups"],
                    median_elapsed_ns=statistics.median(r["elapsed_ns"] for r in repeats),
                    median_process_wall_s=statistics.median(r["process_wall_seconds"] for r in repeats),
                    peak_rss_bytes=max(r["peak_rss_bytes"] for r in repeats), raw_repetitions=repeats)
            result.append(record)
            print(json.dumps(record), flush=True)


if __name__ == "__main__":
    main()
