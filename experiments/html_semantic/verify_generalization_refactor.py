#!/usr/bin/env python3
"""Require full emitted and failed event identity for same-stage pure refactors."""
import argparse
import json
from pathlib import Path

from followup_resource_evaluation import sha256file
from verify_parallel_resource_campaign import verify, read, verified_summaries
from generalization_selector_profile import EVENT_DIGESTS


def verify_pairs(ordinary, counted, pairs):
    instrumented = verify(ordinary, counted)
    normal = verified_summaries(ordinary)
    costs = verified_summaries(counted)
    implementations = ordinary[0]["implementations"]
    labels = set(implementations)
    if (not pairs or len(set(map(tuple, pairs))) != len(pairs) or
            any(a == b or a not in labels or b not in labels or implementations[a] != implementations[b]
                for a, b in pairs)):
        raise ValueError("pure refactor references must be same-stage existing distinct modes")
    results = {}
    for candidate, reference in pairs:
        for workers in (1, 4):
            c, r = normal[candidate, workers], normal[reference, workers]
            cc, rc = costs[candidate, workers], costs[reference, workers]
            if any(c.get(key) is None or c[key] != r.get(key) for key in EVENT_DIGESTS):
                raise ValueError("pure refactor changed complete stage event identity")
            if any(c[field] != r[field] for field in (
                    "attempts", "emitted", "quarantined", "rejected", "output_bytes")):
                raise ValueError("pure refactor changed emitted/failed event totals")
            if any(cc[field] != rc[field] for field in (
                    "attempts", "emitted", "quarantined", "rejected", "output_bytes")):
                raise ValueError("pure refactor changed counted emitted/failed event totals")
            results[f"{candidate}/{reference}/{workers}"] = {
                "event_identity_verified": True, "cohort_output_sha256": c["cohort_output_sha256"],
                "ordinary_attempts_per_trial": c["attempts"], "counted_attempts_per_trial": cc["attempts"],
            }
    return {**instrumented, "pure_refactor_pairs": results}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("ordinary", type=Path)
    p.add_argument("counted", type=Path)
    p.add_argument("--pair", nargs=2, action="append", required=True)
    args = p.parse_args()
    print(json.dumps({**verify_pairs(read(args.ordinary), read(args.counted), args.pair),
                      "ordinary_sha256": sha256file(args.ordinary),
                      "counted_sha256": sha256file(args.counted)}))


if __name__ == "__main__":
    main()
