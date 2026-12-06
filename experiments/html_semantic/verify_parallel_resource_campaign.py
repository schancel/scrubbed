#!/usr/bin/env python3
"""Validate ordinary/count-instrumented campaign identity using aggregate rows."""
import argparse
from collections import defaultdict
import json
from pathlib import Path
import statistics

from followup_resource_evaluation import sha256file, paired_ratios

IDENTITY = ("cohort", "ordered_input_sha256", "manifest_sha256", "size_counts",
            "revisions", "implementations", "probe_sources_sha256", "lexbor_sha256", "compiler")
EVENT_COUNTS = ("emitted", "quarantined", "rejected", "output_bytes")


def read(path):
    with path.open() as file:
        return [json.loads(line) for line in file]


def verified_summaries(report):
    header = report[0]
    expected = {(mode, workers) for mode in header["revisions"] for workers in (1, 4)}
    summaries = {(r["mode"], r["workers"]): r for r in report if r.get("summary")}
    raw = defaultdict(list)
    for row in report:
        if "repeat" in row:
            raw[row["mode"], row["workers"]].append(row)
    if not expected or summaries.keys() != expected or raw.keys() != expected:
        raise ValueError("incomplete mode or trial coverage")
    for key, summary in summaries.items():
        trials = raw[key]
        if (len(trials) != header["repetitions"] or
                {r["repeat"] for r in trials} != set(range(header["repetitions"]))):
            raise ValueError("incomplete balanced trial repetitions")
        attempts = header["cohort"] * header["cycles"] * key[1]
        if any(r["attempts"] != attempts or r["deterministic_attempts"] != attempts for r in trials):
            raise ValueError("incorrect verified attempt counts")
        for hash in ("cohort_output_sha256", "cohort_content_sha256", "cohort_metadata_values_sha256", "cohort_failed_payload_sha256"):
            if any(r.get(hash) != summary.get(hash) for r in trials):
                raise ValueError("summary event digest differs from actual rows")
        # Every numeric metric emitted as a trial median is independently
        # recalculated rather than trusting the report's summaries.
        for field, value in summary.items():
            if field not in ("workers", "trials", "summary") and isinstance(value, (int, float)):
                if value != statistics.median(r[field] for r in trials):
                    raise ValueError("summary median differs from actual rows")
    explicit_pairs = header.get("pairs")
    if explicit_pairs is not None:
        expected_comparisons = {(name, reference, workers)
                                for name, reference in explicit_pairs for workers in (1, 4)}
        actual = [row for row in report if row.get("comparison")]
        if len(actual) != len(expected_comparisons) or {
            (row["mode"], row["reference"], row["workers"]) for row in actual
        } != expected_comparisons:
            raise ValueError("incomplete comparison coverage")
        for row in actual:
            workers = row["workers"]
            target = raw[(row["mode"], workers)]
            baseline = raw[(row["reference"], workers)]
            if row["paired_ratios"] != paired_ratios(target, baseline):
                raise ValueError("comparison ratios differ from actual trials")
            for field in ("cohort_content_sha256", "cohort_metadata_values_sha256", "cohort_failed_payload_sha256"):
                if field in target[0] and field in baseline[0] and row.get(f"{field}_equal") != (
                        target[0][field] == baseline[0][field]):
                    raise ValueError("comparison payload equality differs from actual trials")
    return summaries


def verify(ordinary, counted):
    normal_header, counted_header = ordinary[0], counted[0]
    if normal_header["gc_request_instrumented"] or not counted_header["gc_request_instrumented"]:
        raise ValueError("expected distinct ordinary and counted campaign modes")
    if any(normal_header[key] != counted_header[key] for key in IDENTITY):
        raise ValueError("campaign identity mismatch")
    normal = verified_summaries(ordinary)
    counts = verified_summaries(counted)
    parse = {(r["mode"], r["workers"]): r for r in counted if r.get("native_parse_summary")}
    expected = {(mode, workers) for mode in normal_header["revisions"] for workers in (1, 4)}
    if not expected or normal.keys() != expected or counts.keys() != expected or parse.keys() != expected:
        raise ValueError("incomplete summary coverage")
    for key, row in normal.items():
        other = counts[key]
        for hash in ("cohort_output_sha256", "cohort_content_sha256", "cohort_metadata_values_sha256", "cohort_failed_payload_sha256"):
            if row.get(hash) != other.get(hash):
                raise ValueError("instrumentation changed event digest")
        trials = [r for r in counted if "repeat" in r and (r["mode"], r["workers"]) == key]
        parse_counts = {r["stage_native_parse_calls"] for r in trials}
        if (parse_counts != {parse[key]["native_parse_calls"]} or
                parse[key]["calls_per_attempt"] != parse[key]["native_parse_calls"] / other["attempts"]):
            raise ValueError("native parse summary differs from actual rows")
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
