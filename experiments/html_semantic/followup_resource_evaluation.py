#!/usr/bin/env python3
"""Four-way same-input actual stage benchmark; aggregate-only measurements."""
import argparse
from collections import defaultdict
from dataclasses import dataclass
import hashlib
import json
from pathlib import Path
import platform
import random
import re
import statistics
import subprocess

MODES = ("legacy", "article", "discussion", "combined")
BUCKETS = ("small", "medium", "oversized")
MAX_HTML_BYTES = 1024 * 1024
GC_REQUEST_FIELDS = ("stage_gc_alloc_requests", "stage_gc_realloc_requests",
                     "stage_gc_extend_requests", "stage_gc_extend_successes",
                     "stage_lexbor_alloc_requests", "stage_lexbor_realloc_requests",
                     "stage_lexbor_free_requests", "stage_lexbor_requested_bytes")


@dataclass(frozen=True)
class Mode:
    name: str
    binary: Path
    implementation: str
    instrumented: bool = False


def sha256file(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        while chunk := stream.read(1024 * 1024):
            digest.update(chunk)
    return digest.hexdigest()


def size_bucket(size):
    return BUCKETS[0 if size < 65536 else 1 if size <= MAX_HTML_BYTES else 2]


def development_rows(manifest):
    rows = json.loads(manifest.read_text())
    # Fail closed instead of accidentally treating a reserve as empty input.
    if not rows or any(row.get("partition") != "dev" for row in rows):
        raise ValueError("only development-only manifests are admitted")
    for row in rows:
        path = manifest.resolve().parent / row["path"]
        yield path, row.get("sha256"), size_bucket(path.stat().st_size)


def cohort(manifest, mixed_manifests, cap=20, seed=20261205):
    rng = random.Random(seed)
    seen = set()
    groups = defaultdict(list)
    # Select bounded, size-stratified representative pages. Additional mixed
    # manifests are admitted whole; they are deliberately oversampled.
    for path, digest, bucket in development_rows(manifest):
        digest = digest or sha256file(path)
        if digest in seen:
            continue
        seen.add(digest)
        groups[bucket].append((path, digest))
    result = []
    seen_selected = set()
    for bucket in BUCKETS:
        items = groups[bucket]
        rng.shuffle(items)
        for path, digest in items[:cap]:
            if sha256file(path) != digest:
                raise ValueError("selected input hash does not match manifest")
            result.append(path)
            seen_selected.add(digest)
    for mixed in mixed_manifests:
        for path, digest, _ in development_rows(mixed):
            digest = digest or sha256file(path)
            if digest not in seen_selected:
                if sha256file(path) != digest:
                    raise ValueError("selected mixed input hash does not match manifest")
                result.append(path)
                seen_selected.add(digest)
    rng.shuffle(result)
    if not result or len(result) > 128:
        raise ValueError("invalid selected development cohort size")
    return result


def cohort_summary(paths, manifests):
    hashes = hashlib.sha256()
    sizes = defaultdict(int)
    for path in paths:
        # Hash the exact bounded bytes the native parser sees (plus the
        # sentinel oversize byte) and hash full manifest identity separately.
        with path.open("rb") as f:
            hashes.update(hashlib.sha256(f.read(MAX_HTML_BYTES + 1)).digest())
        sizes[size_bucket(path.stat().st_size)] += 1
    return {"cohort": len(paths), "ordered_input_sha256": hashes.hexdigest(),
            "manifest_sha256": [sha256file(m) for m in manifests],
            "size_counts": dict(sizes)}


def run(mode, workers, docs, paths):
    mac = platform.system() == "Darwin"
    args = ["/usr/bin/time", "-l" if mac else "-v", str(mode.binary),
            *(["--DRT-gcopt=gc:scrubd-bench"] if mode.instrumented else []),
            mode.implementation, str(workers), str(docs), *map(str, paths)]
    # Do not let an exception carrying the command or input file paths
    # escape into normal reports.
    try:
        proc = subprocess.run(args, capture_output=True, text=True, timeout=1200)
    except subprocess.TimeoutExpired:
        raise ValueError(f"{mode.name}: resource probe timed out") from None
    if proc.returncode:
        raise ValueError(f"{mode.name}: probe exited {proc.returncode}") from None
    row = json.loads(proc.stdout)
    pattern = (r"^\s*(\d+)\s+maximum resident set size" if mac else
               r"^\s*Maximum resident set size \(kbytes\):\s*(\d+)")
    match = re.search(pattern, proc.stderr, re.MULTILINE)
    if not match:
        raise ValueError("missing process RSS")
    if (row["implementation"] != mode.implementation or row["workers"] != workers
            or row["attempts"] != workers * docs
            or row["deterministic_attempts"] != row["attempts"]):
        raise ValueError("missing or inconsistent verified attempts")
    if bool(row.get("gc_request_instrumented", False)) != mode.instrumented:
        raise ValueError("allocation request instrumentation mismatch")
    if mode.instrumented and (any(k not in row for k in GC_REQUEST_FIELDS)
            or row["stage_gc_alloc_requests"] <= 0):
        raise ValueError("missing GC allocation request counters")
    row["rss_bytes"] = int(match[1]) * (1 if mac else 1024)
    row["mode"] = mode.name
    row["docs_per_second_with_verifier"] = row["attempts"] * 1e9 / row["wall_ns"]
    row["stage_gc_bytes_per_doc"] = row["stage_gc_bytes"] / row["attempts"]
    return row


def schedule(modes, repeat):
    """Balanced cyclic order, reversed on alternate complete blocks."""
    shift = repeat % len(modes)
    first = modes if repeat // len(modes) % 2 == 0 else modes[::-1]
    return first[shift:] + first[:shift]


def paired_ratios(rows, baseline):
    """Match same repetition blocks; range is observed variability, not a CI."""
    target = {r["repeat"]: r for r in rows}
    reference = {r["repeat"]: r for r in baseline}
    if target.keys() != reference.keys():
        raise ValueError("unbalanced paired trial blocks")
    ratios = {}
    for key in ("p50_ns", "p95_ns", "wall_ns", "rss_bytes",
                "stage_gc_bytes_per_doc", "docs_per_second_with_verifier"):
        values = [target[i][key] / reference[i][key] for i in target if reference[i][key] > 0]
        if values:
            ratios[key] = {"median": statistics.median(values),
                           "min": min(values), "max": max(values),
                           "pairs": len(values)}
    return ratios


def benchmark(modes, paths, cycles, repetitions, workers_list):
    docs = cycles * len(paths)  # each worker sees every page exactly cycles times
    results = defaultdict(list)
    outputs = {}
    for workers in workers_list:
        for repeat in range(repetitions):
            for mode in schedule(modes, repeat):
                row = run(mode, workers, docs, paths)
                row["repeat"] = repeat
                keys = ("cohort_output_sha256", "cohort_content_sha256", "cohort_metadata_values_sha256", "cohort_failed_payload_sha256")
                fingerprint = {key: row[key] for key in keys if key in row}
                previous = outputs.setdefault(mode.name, fingerprint)
                if previous != fingerprint:
                    raise ValueError("nondeterministic output across trials/workers")
                results[workers, mode.name].append(row)
                yield row
    fields = ("attempts", "emitted", "rejected", "quarantined", "output_bytes",
              "p50_ns", "p95_ns", "wall_ns", "stage_ns", "verification_ns",
              "gc_bytes", "stage_gc_bytes", "stage_gc_bytes_per_doc",
              "gc_cycles", "gc_pause_ns", "rss_bytes", "docs_per_second_with_verifier")
    if modes[0].instrumented:
        fields += GC_REQUEST_FIELDS
    for (workers, name), rows in sorted(results.items()):
        yield {"summary": True, "workers": workers, "mode": name,
               "trials": len(rows), **outputs[name],
               "paired_to_legacy": paired_ratios(rows, results[workers, "legacy"])
                   if name != "legacy" and (workers, "legacy") in results else {},
               "size_metrics": {bucket: {k: statistics.median(r["size_metrics"][bucket][k]
                                        for r in rows) for k in ("attempts","p50_ns","p95_ns","stage_gc_bytes")}
                              for bucket in rows[0].get("size_metrics", {})},
               **{k: statistics.median(r[k] for r in rows) for k in fields}}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("manifest", type=Path)
    p.add_argument("--mixed", type=Path, action="append", default=[])
    p.add_argument("--mode", nargs=3, action="append", required=True,
                   metavar=("LABEL", "BINARY", "STAGE"))
    p.add_argument("--baseline-only", action="store_true",
                   help="measure baseline without presenting it as 4-way evidence")
    p.add_argument("--gc-requests", action="store_true",
                   help="separate instrumented request-count run; not a normal speed measurement")
    p.add_argument("--cycles", type=int, default=8)
    p.add_argument("--repetitions", type=int, default=4)
    p.add_argument("--cap-per-size", type=int, default=20)
    args = p.parse_args()
    modes = [Mode(n, Path(b).resolve(), stage, args.gc_requests) for n, b, stage in args.mode]
    expected = {"legacy"} if args.baseline_only else set(MODES)
    if (len(modes) != len(expected) or {m.name for m in modes} != expected
            or not 1 <= args.cycles <= 100 or not 2 <= args.repetitions <= 10
            or not 1 <= args.cap_per_size <= 40):
        p.error("need each named mode exactly once and bounded cycles/repetitions/cap")
    modes = tuple(sorted(modes, key=lambda mode: MODES.index(mode.name)))
    paths = cohort(args.manifest, args.mixed, args.cap_per_size)
    print(json.dumps({**cohort_summary(paths, [args.manifest, *args.mixed]),
                      "binary_sha256": {m.name: sha256file(m.binary) for m in modes},
                      "implementations": {m.name: m.implementation for m in modes},
                      "baseline_only": args.baseline_only,
                      "gc_request_instrumented": args.gc_requests,
                      "cycles": args.cycles, "repetitions": args.repetitions,
                      "platform": platform.platform()}), flush=True)
    for row in benchmark(modes, paths, args.cycles, args.repetitions, (1, 4)):
        print(json.dumps(row), flush=True)


if __name__ == "__main__":
    main()
