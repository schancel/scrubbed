#!/usr/bin/env python3
"""Aggregate wall-stack profile on exact same-path native resource campaign modes.

This measures approximate overlapping stack observations, not copy invocation
counts or byte totals. Each sampled ordinary binary first runs the complete
matching development cohort and must reproduce exact full event identity.
"""
import argparse
import json
from pathlib import Path
import re
import tempfile

from followup_resource_evaluation import Mode, cohort, cohort_summary, run, sha256file
from followup_stack_profile import capture
from generalization_selector_profile import EVENT_DIGESTS, verify_ordinary
from parallel_resource_campaign import (
    PROBE_DIR, PROBE_FILES, WORKTREE, build_binary, checked, is_allowed_stage, resolve_revision,
)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("manifest", type=Path)
    p.add_argument("--mixed", type=Path, action="append", default=[])
    p.add_argument("--repo", type=Path, default=WORKTREE)
    p.add_argument("--lexbor", type=Path, required=True)
    p.add_argument("--mode", nargs=3, action="append", required=True,
                   metavar=("LABEL", "REVISION", "STAGE"))
    p.add_argument("--ordinary", type=Path, required=True)
    p.add_argument("--cap", type=int, default=20)
    p.add_argument("--duration", type=int, default=10)
    args = p.parse_args()
    labels = [label for label, _, _ in args.mode]
    if not 2 <= len(labels) <= 10 or len(set(labels)) != len(labels) or not 1 <= args.cap <= 40:
        p.error("invalid bounded profile mode selection")
    if not 2 <= args.duration <= 30:
        p.error("duration must be 2..30 seconds")
    if any(not re.fullmatch(r"[a-z][a-z0-9-]{0,30}", label) or not is_allowed_stage(stage)
           for label, _, stage in args.mode):
        p.error("unsupported stage or mode label")
    revisions = {label: resolve_revision(args.repo, rev) for label, rev, _ in args.mode}
    implementations = {label: stage for label, _, stage in args.mode}
    paths = cohort(args.manifest, args.mixed, args.cap)
    identity = cohort_summary(paths, [args.manifest, *args.mixed])
    lexbor = args.lexbor.resolve(strict=True)
    runtime_identity = {
        "compiler": checked(["ldc2", "--version"], text=True).splitlines()[0],
        "probe_sources_sha256": {name: sha256file(PROBE_DIR / name) for name in PROBE_FILES},
        "lexbor_sha256": sha256file(lexbor),
    }
    analysis_identity = {name: sha256file(PROBE_DIR / name) for name in (
        "followup_stack_profile.py", "generalization_stack_campaign.py", "generalization_selector_profile.py")}
    with tempfile.TemporaryDirectory(prefix="scrubd-gen-stack-profile-") as tmp:
        output = Path(tmp)
        binaries = {}
        for revision in dict.fromkeys(revisions.values()):
            binary = output / revision
            build_binary(args.repo, revision, binary, lexbor, False)
            binaries[revision] = binary
        events = {}
        for label, _, stage in args.mode:
            mode = Mode(label, binaries[revisions[label]], stage)
            row = run(mode, 1, len(paths), paths)
            events[label] = {key: row[key] for key in EVENT_DIGESTS}
        ordinary = [json.loads(line) for line in args.ordinary.read_text().splitlines()]
        verify_ordinary(ordinary, events, identity, revisions, implementations, runtime_identity)
        profiles = {
            label: {
                "stage": stage, "binary_sha256": sha256file(binaries[revisions[label]]),
                **events[label],
                **capture(binaries[revisions[label]], stage, paths, args.duration, 1),
            }
            for label, _, stage in args.mode
        }
        if runtime_identity["probe_sources_sha256"] != {
            name: sha256file(PROBE_DIR / name) for name in PROBE_FILES
        }:
            raise ValueError("stack probe sources changed during execution")
        if analysis_identity != {name: sha256file(PROBE_DIR / name) for name in analysis_identity}:
            raise ValueError("stack profile analysis sources changed during execution")
        print(json.dumps({**identity, **runtime_identity, "analysis_source_sha256": analysis_identity,
                          "revisions": revisions,
                          "implementations": implementations, "ordinary_sha256": sha256file(args.ordinary),
                          "ordinary_event_parity": True, "workers": 1, "duration_sec": args.duration,
                          "modes": profiles}))


if __name__ == "__main__":
    main()
