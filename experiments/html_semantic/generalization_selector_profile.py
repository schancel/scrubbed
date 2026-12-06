#!/usr/bin/env python3
"""Count selector function entries in real native stages using compiler PGO.

No selector code is amended and no raw profile is published. This is a third,
separate diagnostic configuration, not an ordinary timing measurement. Each
mode uses a single thread and executes exactly one untimed verification pass
followed by one timed pass over a hash-verified development-only cohort.
"""
import argparse
from io import BytesIO
import json
import os
from pathlib import Path
import re
import subprocess
import tarfile
import tempfile

from followup_resource_evaluation import cohort, cohort_summary, sha256file
from parallel_resource_campaign import (
    PROBE_DIR, PROBE_FILES, WORKTREE, checked, resolve_revision, is_allowed_stage,
)

# Restrict output to known exact module/function identities. A type signature
# referencing a same-name function/module must not receive credit.
TRACKED = (
    ("html_main_content", "selectedContentTreeWithSiblings"),
    ("html_main_content", "selectedContentTreeWithSourceNodes"),
    ("html_main_content", "selectedContentTree"),
    ("html_main_content", "linkSiblings"),
    ("html_main_content", "consentOverlayIndex"),
)
EVENT_DIGESTS = (
    "cohort_output_sha256", "cohort_content_sha256",
    "cohort_metadata_values_sha256", "cohort_failed_payload_sha256",
)
REQUIRED = tuple(function for _, function in TRACKED)


def summarize_entries(report):
    if "Instrumentation level: Front-end" not in report:
        raise ValueError("expected source-level compiler instrumentation")
    # LLVM may qualify private static names with a filename; only the exact
    # owning D module/function prefix after the qualifier is admitted.
    pattern = re.compile(r"^  (.+):\n    Hash: [^\n]+\n    Counters: \d+\n    Function count: (\d+)$", re.M)
    result = {}
    for symbol, count in pattern.findall(report):
        name = symbol.rsplit(":", 1)[-1]
        for module, function in TRACKED:
            marker = f"_D7effects{len(module)}{module}{len(function)}{function}"
            if name.startswith(marker):  # mangled component includes exact length
                if function in result:
                    raise ValueError("ambiguous tracked function identity")
                result[function] = int(count)
    if result.keys() != set(REQUIRED):
        raise ValueError("missing tracked selector function profile counts")
    return result


def build_profile_binary(repo, revision, output, lexbor, runtime):
    with tempfile.TemporaryDirectory(prefix="scrubd-selector-profile-source-") as tmp:
        source = Path(tmp)
        archive = checked(["git", "-C", str(repo), "archive", "--format=tar", revision, "source"])
        with tarfile.open(fileobj=BytesIO(archive)) as contents:
            contents.extractall(source, filter="data")
        flags = ["-O2", "-gline-tables-only", "-preview=dip1000", "-Isource", f"-I{WORKTREE}",
                 "-i", "-d-version=FollowupDiscussionStage", "-fprofile-instr-generate"]
        checked(["ldc2", *flags, f"-of={output}", str(PROBE_DIR / PROBE_FILES[0]),
                 str(lexbor), str(runtime)], cwd=source)
        if not output.is_file():
            raise ValueError("profile compiler returned no binary")


def collect(binary, stage, paths, raw_profile, profdata):
    # Capture only aggregate output digest and compiler counts. Never expose
    # argument paths, diagnostics, input text or the raw compiler profile.
    try:
        proc = subprocess.run(
            [str(binary), stage, "1", str(len(paths)), *map(str, paths)],
            capture_output=True, text=True, timeout=1200, check=True,
            env={**os.environ, "LLVM_PROFILE_FILE": str(raw_profile)},
        )
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
        raise ValueError("profile probe failed") from None
    row = json.loads(proc.stdout)
    if (row["implementation"] != stage or row["workers"] != 1 or
            row["attempts"] != len(paths) or row["deterministic_attempts"] != len(paths)):
        raise ValueError("profile probe did not cover complete single-worker cohort")
    if not raw_profile.is_file():
        raise ValueError("profile probe produced no instrumentation artifact")
    report = checked([str(profdata), "show", "--all-functions", "--counts", str(raw_profile)], text=True)
    return {"binary_sha256": sha256file(binary), "profile_sha256": sha256file(raw_profile),
            "stage": stage, "timed_attempts": row["attempts"], "verified": row["deterministic_attempts"],
            "entry_counts_including_verification_pass": summarize_entries(report),
            **{key: row[key] for key in EVENT_DIGESTS}}


def verify_ordinary(report, summary, cohort_identity, revisions, implementations, runtime_identity=None):
    if runtime_identity and any(report[0][key] != value for key, value in runtime_identity.items()):
        raise ValueError("instrumented toolchain/probe differs from ordinary campaign")
    if any(report[0][key] != value for key, value in cohort_identity.items()):
        raise ValueError("instrumented cohort differs from ordinary campaign")
    for label, row in summary.items():
        if (report[0]["revisions"][label] != revisions[label] or
                report[0]["implementations"][label] != implementations[label]):
            raise ValueError("instrumented runtime/stage differs from ordinary campaign")
        matching = [item for item in report if item.get("summary") and
                    item["mode"] == label and item["workers"] == 1]
        if len(matching) != 1 or any(row[key] != matching[0][key] for key in EVENT_DIGESTS):
            raise ValueError("compiler-profile instrumentation changed emitted/failed event identity")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("manifest", type=Path)
    p.add_argument("--mixed", type=Path, action="append", default=[])
    p.add_argument("--repo", type=Path, default=WORKTREE)
    p.add_argument("--lexbor", type=Path, required=True)
    p.add_argument("--profile-runtime", type=Path, required=True)
    p.add_argument("--llvm-profdata", type=Path, required=True)
    p.add_argument("--mode", nargs=3, action="append", required=True, metavar=("LABEL", "REVISION", "STAGE"))
    p.add_argument("--ordinary", required=True, type=Path, help="matched ordinary campaign aggregate")
    p.add_argument("--cap", type=int, default=20)
    args = p.parse_args()
    labels = [label for label, _, _ in args.mode]
    if not 2 <= len(labels) <= 10 or len(set(labels)) != len(labels) or not 1 <= args.cap <= 40:
        p.error("invalid bounded mode/cap selection")
    if any(not re.fullmatch(r"[a-z][a-z0-9-]{0,30}", label) or not is_allowed_stage(stage)
           for label, _, stage in args.mode):
        p.error("unsupported profile mode")
    revisions = {label: resolve_revision(args.repo, rev) for label, rev, _ in args.mode}
    implementations = {label: stage for label, _, stage in args.mode}
    paths = cohort(args.manifest, args.mixed, args.cap)
    identity = cohort_summary(paths, [args.manifest, *args.mixed])
    runtime_identity = {
        "compiler": checked(["ldc2", "--version"], text=True).splitlines()[0],
        "probe_sources_sha256": {name: sha256file(PROBE_DIR / name) for name in PROBE_FILES},
        "lexbor_sha256": sha256file(args.lexbor),
    }
    analysis_digest = sha256file(Path(__file__))
    with tempfile.TemporaryDirectory(prefix="scrubd-selector-profile-") as tmp:
        output = Path(tmp)
        binaries = {}
        for revision in dict.fromkeys(revisions.values()):
            binary = output / revision
            build_profile_binary(args.repo, revision, binary, args.lexbor.resolve(strict=True),
                                 args.profile_runtime.resolve(strict=True))
            binaries[revision] = binary
        summary = {label: collect(binaries[revisions[label]], stage, paths,
                                  output / f"{label}.profraw", args.llvm_profdata.resolve(strict=True))
                   for label, _, stage in args.mode}
        ordinary = [json.loads(line) for line in args.ordinary.read_text().splitlines()]
        verify_ordinary(ordinary, summary, identity, revisions, implementations, runtime_identity)
        if runtime_identity["probe_sources_sha256"] != {
            name: sha256file(PROBE_DIR / name) for name in PROBE_FILES
        }:
            raise ValueError("profile probe sources changed during execution")
        if analysis_digest != sha256file(Path(__file__)):
            raise ValueError("profile analysis source changed during execution")
        print(json.dumps({**identity, **runtime_identity, "analysis_source_sha256": analysis_digest,
                          "revisions": revisions, "implementations": implementations,
                          "profile_runtime_sha256": sha256file(args.profile_runtime),
                          "llvm_profdata_version": checked([str(args.llvm_profdata), "--version"], text=True).splitlines()[0],
                          "ordinary_sha256": sha256file(args.ordinary),
                          "ordinary_event_parity": True, "workers": 1, "passes_per_doc": 2,
                          "modes": summary}))


if __name__ == "__main__":
    main()
