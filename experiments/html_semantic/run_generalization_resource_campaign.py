#!/usr/bin/env python3
"""Execute fixed accepted-mask actual native resource ablations, ordinary + counted.

All admissions are explicit development manifests. The plan and outputs
contain only hashes, mode keys, immutable revisions and aggregate results.
"""
import argparse
import json
from pathlib import Path
import subprocess
import sys

from followup_resource_evaluation import cohort, cohort_summary, sha256file
from generalization_resource_modes import flags_for_mask
from generalization_selector_profile import EVENT_DIGESTS
from parallel_resource_campaign import (
    PROBE_DIR, PROBE_FILES, WORKTREE, resolve_revision, validate_modes,
)
from verify_parallel_resource_campaign import read, verify, verified_summaries


def mask_enabled(mask, bit):
    return bool(mask & bit)


def campaign_plan(prior, reference, candidate, mask):
    flags_for_mask(mask)
    core_modes = [
        ("prior-pipeline", prior, "metadata-discussion"),
        ("reference-fused", reference, "ownership-fused"),
        ("candidate-fused", candidate, "ownership-fused"),
        ("reference-full", reference, "ownership-all"),
        ("candidate-old-full", candidate, "ownership-all"),
        ("candidate-generalized", candidate, f"ownership-gen-all-{mask}"),
        ("prior-source-pipeline", prior, "metadata-discussion-source-all"),
        ("reference-full-source", reference, "ownership-all-source"),
        ("candidate-old-source", candidate, "ownership-all-source"),
        ("candidate-generalized-source", candidate, f"ownership-gen-source-{mask}"),
    ]
    core_pairs = [
        ("reference-fused", "prior-pipeline"),
        ("candidate-fused", "reference-fused"),
        ("candidate-old-full", "reference-full"),
        ("candidate-generalized", "candidate-old-full"),
        ("candidate-generalized", "reference-full"),
        ("candidate-generalized", "prior-pipeline"),
        ("candidate-old-source", "reference-full-source"),
        ("candidate-generalized-source", "candidate-old-source"),
        ("candidate-generalized-source", "reference-full-source"),
        ("candidate-generalized-source", "prior-source-pipeline"),
    ]
    result = {"core": {"modes": core_modes, "pairs": core_pairs}}
    editor, editor_pairs = [], []
    def mode(modes, label, stage):
        modes.append((label, candidate, stage))
    def compare(modes, pairs, label, stage, reference_label):
        mode(modes, label, stage)
        pairs.append((label, reference_label))

    if mask & (1 | 32):
        mode(editor, "base-editorial", "ownership-editorial")
        if mask_enabled(mask, 1):
            compare(editor, editor_pairs, "fragmented", "ownership-generalized-editorial", "base-editorial")
        if mask_enabled(mask, 32):
            compare(editor, editor_pairs, "unclassified", "ownership-generalized-unclassified", "base-editorial")
    if mask & (2 | 64 | 128):
        mode(editor, "base-owned-region", "ownership-owned-region")
        if mask_enabled(mask, 2):
            compare(editor, editor_pairs, "table-headers", "ownership-generalized-tables", "base-owned-region")
        if mask_enabled(mask, 64):
            compare(editor, editor_pairs, "document-support", "ownership-generalized-document-support", "base-owned-region")
        if mask_enabled(mask, 128):
            compare(editor, editor_pairs, "primary-column-support",
                    "ownership-generalized-primary-column-support", "document-support")
    if editor:
        result["editorial-structure"] = {"modes": editor, "pairs": editor_pairs}

    evidence, evidence_pairs = [], []
    if mask & (4 | 256):
        mode(evidence, "base-alternates", "ownership-alternates")
        if mask_enabled(mask, 4):
            compare(evidence, evidence_pairs, "alternates", "ownership-generalized-alternates", "base-alternates")
        if mask_enabled(mask, 256):
            compare(evidence, evidence_pairs, "structured-alternates",
                    "ownership-generalized-structured-alternates", "base-alternates")
    if mask_enabled(mask, 8):
        mode(evidence, "base-discussion", "ownership-discussion")
        compare(evidence, evidence_pairs, "discussion", "ownership-generalized-discussion", "base-discussion")
    if mask_enabled(mask, 16):
        mode(evidence, "base-source-metadata", "ownership-fused-source-render")
        compare(evidence, evidence_pairs, "source-metadata", "ownership-generalized-metadata-source", "base-source-metadata")
        mode(evidence, "base-metadata", "ownership-fused")
        compare(evidence, evidence_pairs, "metadata", "ownership-generalized-metadata", "base-metadata")
    if evidence:
        result["evidence-identity"] = {"modes": evidence, "pairs": evidence_pairs}
    return result


def stage_parity_report(report, pairs):
    summaries = verified_summaries(report)
    coverage = {}
    for candidate, reference in pairs:
        if report[0]["implementations"][candidate] != report[0]["implementations"][reference]:
            raise ValueError("expected equivalent prior profile comparison")
        for workers in (1, 4):
            a, b = summaries[candidate, workers], summaries[reference, workers]
            fields = [*EVENT_DIGESTS, "attempts", "emitted", "rejected", "quarantined", "output_bytes"]
            exact = {key: a[key] == b[key] for key in fields}
            coverage[f"{candidate}/{reference}/{workers}"] = exact
    return {"all_equal": all(all(fields.values()) for fields in coverage.values()),
            "same_stage_old_profile_identity": coverage}


def save_json(path, obj):
    with path.open("x") as output:
        json.dump(obj, output)
        output.write("\n")


def run_to_file(args, output, label):
    with output.open("xb") as stream:
        try:
            p = subprocess.run(args, stdout=stream, stderr=subprocess.PIPE, timeout=7200)
        except subprocess.TimeoutExpired:
            raise ValueError(f"{label}: execution timed out; partial aggregate retained") from None
    if p.returncode:
        raise ValueError(f"{label}: execution failed with status {p.returncode}; partial aggregate retained")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("manifest", type=Path)
    p.add_argument("--mixed", type=Path, action="append", default=[])
    p.add_argument("--repo", type=Path, default=WORKTREE)
    p.add_argument("--lexbor", type=Path, required=True)
    p.add_argument("--prior", required=True)
    p.add_argument("--reference", required=True)
    p.add_argument("--candidate", required=True)
    p.add_argument("--mask", type=int, required=True)
    p.add_argument("--output-dir", type=Path, required=True)
    p.add_argument("--cap", type=int, default=40)
    p.add_argument("--cycles", type=int, default=1)
    p.add_argument("--profiles", action="store_true", help="also run core compiler-entry and sampled wall-stack profiles")
    p.add_argument("--profile-runtime", type=Path)
    p.add_argument("--llvm-profdata", type=Path)
    args = p.parse_args()
    flags = flags_for_mask(args.mask)
    if args.profiles and (args.profile_runtime is None or args.llvm_profdata is None):
        p.error("compiler profiles require runtime archive and llvm-profdata")
    prior, reference, candidate = (resolve_revision(args.repo, rev) for rev in (args.prior, args.reference, args.candidate))
    campaigns = campaign_plan(prior, reference, candidate, args.mask)
    cohort_identity = cohort_summary(cohort(args.manifest, args.mixed, args.cap), [args.manifest, *args.mixed])
    for campaign in campaigns.values():
        campaign["repetitions"] = len(campaign["modes"])
        validate_modes(campaign["modes"], campaign["pairs"], args.cycles, campaign["repetitions"], args.cap)
    args.output_dir.mkdir(parents=True, exist_ok=False)
    probe_identity = {name: sha256file(PROBE_DIR / name) for name in PROBE_FILES}
    harness = (*PROBE_FILES, "run_generalization_resource_campaign.py",
               "parallel_resource_campaign.py", "followup_resource_evaluation.py",
               "verify_parallel_resource_campaign.py", "generalization_resource_modes.py",
               "generalization_selector_profile.py", "generalization_stack_campaign.py",
               "followup_stack_profile.py")
    harness_identity = {name: sha256file(PROBE_DIR / name) for name in harness}
    save_json(args.output_dir / "resource-plan.json", {
        **cohort_identity, "prior": prior, "reference": reference, "candidate": candidate,
        "mask": args.mask, "enabled_flags": flags, "cycles": args.cycles, "cap": args.cap,
        "probe_sources_sha256": probe_identity, "harness_source_sha256": harness_identity,
        "campaigns": campaigns})
    dev = [str(args.manifest), "--lexbor", str(args.lexbor), "--repo", str(args.repo), "--cap", str(args.cap)]
    for manifest in args.mixed:
        dev.extend(("--mixed", str(manifest)))
    output_artifacts = []
    old_profile_parity = None
    for label, campaign in campaigns.items():
        modes = [value for mode in campaign["modes"] for value in ("--mode", *mode)]
        pairs = [value for pair in campaign["pairs"] for value in ("--pair", *pair)]
        command = [sys.executable, str(PROBE_DIR / "parallel_resource_campaign.py"), *dev,
                   "--cycles", str(args.cycles), "--repetitions", str(campaign["repetitions"]), *modes, *pairs]
        ordinary = args.output_dir / f"{label}-normal.jsonl"
        counted = args.output_dir / f"{label}-counted.jsonl"
        parity = args.output_dir / f"{label}-parity.json"
        run_to_file(command, ordinary, label + " ordinary")
        run_to_file([*command, "--counted"], counted, label + " counted")
        ordinary_rows, counted_rows = read(ordinary), read(counted)
        result = verify(ordinary_rows, counted_rows)
        if any(ordinary_rows[0][field] != cohort_identity[field] for field in cohort_identity):
            raise ValueError("campaign cohort changed after planning")
        if ordinary_rows[0]["probe_sources_sha256"] != probe_identity:
            raise ValueError("campaign probe identity changed after planning")
        save_json(parity, {**result, "ordinary_sha256": sha256file(ordinary), "counted_sha256": sha256file(counted)})
        output_artifacts.extend((ordinary, counted, parity))
        if label == "core":
            old_pairs = [("candidate-fused", "reference-fused"),
                         ("candidate-old-full", "reference-full"),
                         ("candidate-old-source", "reference-full-source")]
            old_profile_parity = stage_parity_report(ordinary_rows, old_pairs)
            old_report = args.output_dir / "prior-profile-parity.json"
            save_json(old_report, old_profile_parity)
            output_artifacts.append(old_report)
    if args.profiles:
        # Profile only meaningful core representatives; all independent
        # option modes still have full matched actual latency/allocation data.
        wanted = {"reference-fused", "candidate-fused", "reference-full", "candidate-old-full",
                  "candidate-generalized", "candidate-generalized-source"}
        modes = [value for m in campaigns["core"]["modes"] if m[0] in wanted for value in ("--mode", *m)]
        profile_common = [*dev, "--ordinary", str(args.output_dir / "core-normal.jsonl"), *modes]
        entries = args.output_dir / "core-selector-profile.json"
        stacks = args.output_dir / "core-wall-stack-profile.json"
        run_to_file([sys.executable, str(PROBE_DIR / "generalization_selector_profile.py"), *profile_common,
                     "--profile-runtime", str(args.profile_runtime), "--llvm-profdata", str(args.llvm_profdata)],
                    entries, "core selector profile")
        run_to_file([sys.executable, str(PROBE_DIR / "generalization_stack_campaign.py"), *profile_common],
                    stacks, "core wall stack profile")
        output_artifacts.extend((entries, stacks))
    if harness_identity != {name: sha256file(PROBE_DIR / name) for name in harness}:
        raise ValueError("campaign harness sources changed")
    receipt = {
        "candidate": candidate, "mask": args.mask, "old_profile_parity": old_profile_parity,
        "plan_sha256": sha256file(args.output_dir / "resource-plan.json"),
        "artifact_sha256": {path.name: sha256file(path) for path in output_artifacts},
        "all_required_gates": old_profile_parity["all_equal"],
    }
    save_json(args.output_dir / ("resource-success.json" if receipt["all_required_gates"] else
                                 "resource-complete-with-parity-failure.json"), receipt)
    if not receipt["all_required_gates"]:
        raise ValueError("prior profile changed; exact evidence retained for review")


if __name__ == "__main__":
    main()
