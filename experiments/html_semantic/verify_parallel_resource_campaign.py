#!/usr/bin/env python3
"""Validate ordinary/count-instrumented campaign identity using aggregate rows."""
import argparse
import json
from pathlib import Path

from followup_resource_evaluation import sha256file

IDENTITY = ("cohort", "ordered_input_sha256", "manifest_sha256", "size_counts",
            "revisions", "implementations", "probe_sources_sha256", "lexbor_sha256", "compiler")
EVENT_COUNTS = ("emitted", "quarantined", "rejected", "output_bytes")


def read(path):
    with path.open() as file:
        return [json.loads(line) for line in file]


def verify(ordinary, counted):
    normal_header, counted_header = ordinary[0], counted[0]
    if normal_header["gc_request_instrumented"] or not counted_header["gc_request_instrumented"]:
        raise ValueError("expected distinct ordinary and counted campaign modes")
    if any(normal_header[key] != counted_header[key] for key in IDENTITY):
        raise ValueError("campaign identity mismatch")
    normal = {(r["mode"], r["workers"]): r for r in ordinary if r.get("summary")}
    counts = {(r["mode"], r["workers"]): r for r in counted if r.get("summary")}
    parse = {(r["mode"], r["workers"]): r for r in counted if r.get("native_parse_summary")}
    expected = {(mode, workers) for mode in normal_header["revisions"] for workers in (1, 4)}
    if not expected or normal.keys() != expected or counts.keys() != expected or parse.keys() != expected:
        raise ValueError("incomplete summary coverage")
    for key, row in normal.items():
        other = counts[key]
        if row["cohort_output_sha256"] != other["cohort_output_sha256"]:
            raise ValueError("instrumentation changed complete event digest")
        # Number of cycles may differ, so compare normalized event totals.
        if any(row[k] * other["attempts"] != other[k] * row["attempts"] for k in EVENT_COUNTS):
            raise ValueError("instrumentation changed event counts/bytes")
    return {"parity_verified": True, "compared_modes": len(normal_header["revisions"]),
            "matched_worker_modes": len(expected),
            "cohort_output_sha256": {f"{mode}/{workers}": row["cohort_output_sha256"]
                                     for (mode, workers), row in normal.items()},
            "ordinary_timed_attempts": sum(r["attempts"] for r in ordinary if "repeat" in r),
            "counted_timed_attempts": sum(r["attempts"] for r in counted if "repeat" in r)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ordinary", type=Path)
    parser.add_argument("counted", type=Path)
    args = parser.parse_args()
    print(json.dumps({**verify(read(args.ordinary), read(args.counted)),
                      "ordinary_sha256": sha256file(args.ordinary),
                      "counted_sha256": sha256file(args.counted)}))


if __name__ == "__main__":
    main()
