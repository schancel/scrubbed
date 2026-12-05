#!/usr/bin/env python3
"""Verify exact actual native executor event parity on all dev inputs.

Only ordered aggregate digests/counts are published. A failing batch number
is exposed, not private paths or document text. This tool does not admit
final data.
"""
import argparse
import hashlib
import json
from pathlib import Path

from followup_resource_evaluation import Mode, development_rows, sha256file, run


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("manifests", nargs="+", type=Path)
    p.add_argument("--baseline", type=Path, required=True)
    p.add_argument("--candidate", type=Path, required=True)
    p.add_argument("--batch-size", type=int, default=96)
    p.add_argument("--stage", default="html-discussion-split")
    args = p.parse_args()
    if not 1 <= args.batch_size <= 128:
        p.error("batch-size 1..128")
    paths = []
    seen = set()
    for manifest in args.manifests:
        for path, digest, _ in development_rows(manifest):
            actual = sha256file(path)
            if digest and actual != digest:
                raise ValueError("development input hash mismatch")
            if actual not in seen:
                seen.add(actual)
                paths.append(path)
    if not paths:
        raise ValueError("empty parity cohort")
    modes = [
        Mode("baseline", args.baseline.resolve(), args.stage),
        Mode("candidate", args.candidate.resolve(), args.stage),
    ]
    output_digest = hashlib.sha256()
    fields = ("attempts", "emitted", "quarantined", "rejected", "output_bytes",
              "deterministic_attempts", "cohort_output_sha256")
    totals = dict.fromkeys(fields[:-1], 0)
    for begin in range(0, len(paths), args.batch_size):
        batch = paths[begin:begin + args.batch_size]
        reference, candidate = [run(mode, 1, len(batch), batch) for mode in modes]
        if any(reference[k] != candidate[k] for k in fields):
            raise ValueError(f"event parity mismatch in private batch {begin // args.batch_size}")
        output_digest.update(bytes.fromhex(reference["cohort_output_sha256"]))
        for k in totals:
            totals[k] += reference[k]
    print(json.dumps({"manifest_sha256": [sha256file(m) for m in args.manifests],
                      "ordered_batch_digest": output_digest.hexdigest(),
                      "baseline_sha256": sha256file(args.baseline),
                      "candidate_sha256": sha256file(args.candidate),
                      "stage": args.stage, "batch_size": args.batch_size,
                      **totals, "exact_event_parity": True}))


if __name__ == "__main__":
    main()
