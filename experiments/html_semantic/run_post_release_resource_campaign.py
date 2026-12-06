#!/usr/bin/env python3
"""Matched tag/candidate ordinary+counted resource gates for post-release work.

Only explicitly admitted DEVELOPMENT manifests may be passed. No per-source
report, credentials, paths or source text are included in the aggregate receipt.
"""
import argparse
import json
from pathlib import Path
import sys

from followup_resource_evaluation import cohort, cohort_summary, sha256file
from generalization_resource_modes import post_flags_for_mask
from generalization_selector_profile import EVENT_DIGESTS
from parallel_resource_campaign import PROBE_DIR, PROBE_FILES, WORKTREE, resolve_revision, validate_modes
from run_generalization_resource_campaign import run_to_file, save_json
from verify_parallel_resource_campaign import read, verify, verified_summaries


def plan(reference, candidate, mask):
    post_flags_for_mask(mask)
    # Each group is a full rotation; modes explicit and paired only within
    # group. Default and old non-generalized paths must remain byte exact.
    def direct(stages):
        modes = []
        pairs = []
        for alias, stage in stages:
            modes.extend(((f"tag-{alias}", reference, stage), (f"new-{alias}", candidate, stage)))
            pairs.append((f"new-{alias}", f"tag-{alias}"))
        return {"modes": modes, "pairs": pairs, "exact": pairs}
    main = direct([("raw-plain", "html-main-content"), ("raw-md", "html-main-content-markdown"),
                   ("fused-plain", "native-shared-plain"), ("fused-md", "native-shared-article"),
                   ("fused-auto", "native-shared-article-auto")])
    explicit = direct([("seq-plain", "metadata-plain"), ("seq-md", "metadata-article"),
                       ("seq-render", "metadata-article-all"), ("fused-render", "native-shared-article-all"),
                       ("seq-auto", "metadata-article-auto")])
    ownership = direct([("default", "ownership-default"), ("fused", "ownership-fused"),
                        ("old", "ownership-all"), ("old-source", "ownership-all-source")])
    options = {"modes": [("tag-mask511", reference, "ownership-gen-all-511"),
                         ("new-mask511", candidate, "ownership-gen-all-511"),
                         ("tag-src511", reference, "ownership-gen-source-511"),
                         ("new-src511", candidate, "ownership-gen-source-511")],
               "pairs": [("new-mask511", "tag-mask511"), ("new-src511", "tag-src511")],
               "exact": []}
    if mask != 511:
        options["modes"].extend((("new-full", candidate, f"ownership-post-all-{mask}"),
                                 ("new-full-src", candidate, f"ownership-post-source-{mask}")))
        options["pairs"].extend((("new-full", "tag-mask511"), ("new-full-src", "tag-src511"),
                                 ("new-full", "new-mask511"), ("new-full-src", "new-src511")))
    groups = {"main": main, "explicit": explicit, "ownership": ownership, "opt-in": options}
    bits = [(bit, label) for bit, label in ((512, "markup"), (1024, "ui"), (2048, "discussion"),
        (4096, "metadata"), (8192, "scoped-header"), (16384, "tie"), (32768, "list"), (65536, "lazy-image"))
        if mask & bit]
    if bits:
        individual = {"modes": [("base-511", candidate, "ownership-gen-source-511")],
                      "pairs": [], "exact": []}
        for bit, label in bits:
            individual["modes"].append((label, candidate, f"ownership-post-source-{511 | bit}"))
            individual["pairs"].append((label, "base-511"))
        groups["individual"] = individual
    return groups


def exact_report(rows, pairs):
    summaries = verified_summaries(rows)
    result = {}
    for candidate, baseline in pairs:
        for workers in (1, 4):
            a, b = summaries[candidate, workers], summaries[baseline, workers]
            result[f"{candidate}/{baseline}/{workers}"] = {key: a[key] == b[key]
                for key in (*EVENT_DIGESTS, "attempts", "emitted", "rejected", "quarantined", "output_bytes")}
    return result


def execute(args):
    reference, candidate = (resolve_revision(args.repo, r) for r in (args.reference, args.candidate))
    campaigns = plan(reference, candidate, args.mask)
    if args.group:
        campaigns = {k: v for k, v in campaigns.items() if k in args.group}
    for campaign in campaigns.values():
        campaign["repetitions"] = len(campaign["modes"]) * args.rotations
        validate_modes(campaign["modes"], campaign["pairs"], 1, campaign["repetitions"], args.cap)
    manifests = [args.manifest, *args.mixed]
    rows = cohort(args.manifest, args.mixed, args.cap)
    identity = cohort_summary(rows, manifests)
    args.output_dir.mkdir(exist_ok=False, parents=True)
    source_identity = {filename: sha256file(PROBE_DIR / filename) for filename in (*PROBE_FILES,
        "parallel_resource_campaign.py", "followup_resource_evaluation.py", "verify_parallel_resource_campaign.py",
        "generalization_resource_modes.py", Path(__file__).name)}
    save_json(args.output_dir / "plan.json", {"reference": reference, "candidate": candidate,
        "mask": args.mask, "cohort_identity": identity, "source_identity": source_identity,
        "plans": campaigns})
    result = {}
    common = [str(args.manifest), "--lexbor", str(args.lexbor), "--repo", str(args.repo),
              "--cap", str(args.cap), "--cycles", "1"]
    for manifest in args.mixed:
        common.extend(("--mixed", str(manifest)))
    for group, spec in campaigns.items():
        command = [sys.executable, str(PROBE_DIR / "parallel_resource_campaign.py"), *common,
                   "--repetitions", str(spec["repetitions"])]
        for mode in spec["modes"]:
            command.extend(("--mode", *mode))
        for pair in spec["pairs"]:
            command.extend(("--pair", *pair))
        ordinary, counted = (args.output_dir / f"{group}-{kind}.jsonl" for kind in ("normal", "counted"))
        run_to_file(command, ordinary, group + " ordinary")
        run_to_file([*command, "--counted"], counted, group + " counted")
        normal_rows, counted_rows = read(ordinary), read(counted)
        parity = verify(normal_rows, counted_rows)
        if any(normal_rows[0][k] != v for k, v in identity.items()):
            raise ValueError("campaign cohort changed")
        exact = exact_report(normal_rows, spec["exact"])
        result[group] = {"parity": parity, "exact": exact,
                         "exact_pass": all(all(fields.values()) for fields in exact.values()),
                         "ordinary_sha256": sha256file(ordinary), "counted_sha256": sha256file(counted),
                         "summaries": [r for r in normal_rows if r.get("summary")],
                         "comparisons": [r for r in normal_rows if r.get("comparison")],
                         "parse_counters": [r for r in counted_rows if r.get("native_parse_summary")]}
        save_json(args.output_dir / f"{group}-summary.json", result[group])
    if source_identity != {k: sha256file(PROBE_DIR / k) for k in source_identity}:
        raise ValueError("benchmark harness changed")
    passed = all(r["exact_pass"] for r in result.values())
    save_json(args.output_dir / "receipt.json", {"reference": reference,"candidate": candidate,
        "mask": args.mask,"cohort": identity, "plan_sha256": sha256file(args.output_dir / "plan.json"),
        "groups": result, "unchanged_profile_parity": passed})
    if not passed:
        raise ValueError("unchanged profile mismatch; exact aggregate evidence retained")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("manifest", type=Path)
    p.add_argument("--mixed", action="append", type=Path, default=[])
    p.add_argument("--repo", type=Path, default=WORKTREE)
    p.add_argument("--lexbor", type=Path, required=True)
    p.add_argument("--reference", required=True)
    p.add_argument("--candidate", required=True)
    p.add_argument("--mask", type=int, required=True)
    p.add_argument("--output-dir", type=Path, required=True)
    p.add_argument("--rotations", type=int, choices=range(1, 5), default=1)
    p.add_argument("--cap", type=int, choices=range(1, 41), default=40)
    p.add_argument("--group", choices=("main", "explicit", "ownership", "opt-in", "individual"), action="append")
    execute(p.parse_args())


if __name__ == "__main__":
    main()
