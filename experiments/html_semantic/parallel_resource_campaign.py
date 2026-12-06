#!/usr/bin/env python3
"""Measure explicit immutable lane/revision/stage ablations on development data.

Unlike the historical fixed four modes, this pairs each lane with its chosen
same-path reference. Ordinary timings and counted requests are separate runs;
all output is aggregate-only. Raw corpus rows and diagnostic paths are private.
"""
import argparse
from collections import defaultdict
from io import BytesIO
import json
from pathlib import Path
import platform
import re
import shutil
import subprocess
import tarfile
import tempfile

from followup_resource_evaluation import (
    Mode, benchmark, cohort, cohort_summary, paired_ratios, sha256file,
)

PROBE_DIR = Path(__file__).resolve().parent
WORKTREE = PROBE_DIR.parent.parent
PROBE_FILES = ("followup_resource_probe.d", "followup_gc_counter.d", "followup_lexbor_counter.d",
               "parallel_parse_counter.d", "generalization_resource_modes.d")
ALLOWED_STAGES = {"html-main-content", "html-main-content-markdown", "html-discussion-split",
                  "metadata-plain", "native-shared-plain", "native-shared-article",
                  "native-shared-article-all", "native-shared-article-auto", "metadata-article-auto",
                  "html-semantic-split", "html-metadata-annotate",
                  "metadata-article", "metadata-discussion", "html-markdown",
                  "metadata-article-gfm", "metadata-article-spans", "html-markdown-gfm", "html-markdown-spans",
                  "metadata-discussion-gfm", "metadata-discussion-spans",
                  "metadata-article-all", "html-markdown-all", "metadata-discussion-all",
                  "metadata-article-source", "metadata-discussion-source",
                  "metadata-article-source-all", "metadata-discussion-source-all",
                  "html-main-content-markdown-all", "html-discussion-split-all",
                  "ownership-default", "ownership-fused", "ownership-fused-source", "ownership-fused-source-render",
                  "ownership-editorial", "ownership-alternates", "ownership-region",
                  "ownership-discussion", "ownership-all", "ownership-all-source"}


def is_allowed_stage(stage):
    from generalization_resource_modes import generalized_stage_allowed
    return stage in ALLOWED_STAGES or generalized_stage_allowed(stage)


def checked(args, **kwargs):
    try:
        return subprocess.run(args, capture_output=True, check=True, timeout=1200, **kwargs).stdout
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        # Compiler/parser/path diagnostics can contain local private paths.
        raise ValueError(f"runtime build command failed ({type(error).__name__})") from None


def resolve_revision(repo, revision):
    result = checked(["git", "-C", str(repo), "rev-parse", "--verify", "--end-of-options", f"{revision}^{{commit}}"], text=True).strip()
    if not re.fullmatch(r"[0-9a-f]{40}", result):
        raise ValueError("expected exact commit SHA")
    return result


def validate_modes(mode_specs, pairs, cycles, repetitions, cap):
    names = [name for name, _, _ in mode_specs]
    if not 2 <= len(names) <= 10 or len(set(names)) != len(names):
        raise ValueError("need 2–10 distinct mode labels")
    if any(not re.fullmatch(r"[a-z][a-z0-9-]{0,30}", name) for name in names):
        raise ValueError("invalid mode label")
    if any(not is_allowed_stage(stage) for _, _, stage in mode_specs):
        raise ValueError("unsupported benchmark stage")
    if not 1 <= cycles <= 100 or not 1 <= cap <= 40:
        raise ValueError("cycles/cap outside benchmark bounds")
    if not len(names) <= repetitions <= len(names) * 4 or repetitions % len(names):
        raise ValueError("repetitions must comprise complete balanced mode rotations")
    if not pairs or any(n not in names or r not in names or n == r for n, r in pairs):
        raise ValueError("each comparison requires distinct existing mode labels")
    if len(set(map(tuple, pairs))) != len(pairs):
        raise ValueError("duplicate comparison pair")


def build_binary(repo, revision, output, lexbor, counted):
    # Never compile mutable lane worktrees. Archive exact commits and use a
    # fixed probe/allocator implementation from this worktree for all modes.
    with tempfile.TemporaryDirectory(prefix="scrubd-resource-runtime-") as tmp:
        source = Path(tmp)
        archive = checked(["git", "-C", str(repo), "archive", "--format=tar", revision, "source"])
        with tarfile.open(fileobj=BytesIO(archive)) as contents:
            contents.extractall(source, filter="data")
        flags = ["-O2", "-gline-tables-only", "-preview=dip1000", "-Isource", f"-I{WORKTREE}", "-i"]
        if (source / "source/effects/html_semantic_split_stage.d").is_file():
            flags.append("-d-version=FollowupDiscussionStage")
        if counted:
            flags.extend(["-d-version=FollowupAllocationProbe", "-d-version=ParallelParseCount"])
        checked(["ldc2", *flags, f"-of={output}", str(PROBE_DIR / PROBE_FILES[0]), str(lexbor)], cwd=source)
        if not output.is_file():
            raise ValueError("compiler returned no runtime binary")


def counted_archive(archive, output):
    # OS ABI uses a leading underscore on Darwin. Rename both the definition
    # and native-internal references; the only process entry wrapper is the
    # experiment's C linkage function. All other archive bytes/code are kept.
    prefix = "_" if platform.system() == "Darwin" else ""
    tool = shutil.which("llvm-objcopy")
    if tool is None and platform.system() == "Darwin":
        tool = shutil.which("brew") and checked(["brew", "--prefix", "llvm"], text=True).strip() + "/bin/llvm-objcopy"
    if tool is None:
        tool = shutil.which("objcopy")
    if tool is None:
        raise ValueError("parse counter requires llvm-objcopy/objcopy")
    checked([tool, "--redefine-sym", f"{prefix}lxb_html_document_parse={prefix}scrubd_bench_lexbor_document_parse",
             str(archive), str(output)])
    # Confirm the renamed global symbol exists exactly once and no original
    # definition remains. Other callers in the archive may reference inner.
    symbols = checked(["nm", "-g", str(output)], text=True)
    defs = [line for line in symbols.splitlines() if re.search(r"\bT " + prefix + r"scrubd_bench_lexbor_document_parse$", line)]
    if len(defs) != 1 or re.search(r"\bT " + prefix + r"lxb_html_document_parse$", symbols, re.MULTILINE):
        raise ValueError("unexpected parse entry symbol layout")
    return output


def comparisons(rows, pairs):
    raw = defaultdict(list)
    for row in rows:
        if not row.get("summary"):
            raw[row["workers"], row["mode"]].append(row)
    for name, ref in pairs:
        for workers in (1, 4):
            yield {"comparison": True, "mode": name, "reference": ref,
                   "workers": workers,
                   "paired_ratios": paired_ratios(raw[workers, name], raw[workers, ref]),
                   **{f"{key}_equal": raw[workers, name][0][key] == raw[workers, ref][0][key]
                      for key in ("cohort_content_sha256", "cohort_metadata_values_sha256", "cohort_failed_payload_sha256")
                      if key in raw[workers,name][0] and key in raw[workers,ref][0]}}


def parse_summaries(rows):
    by_mode = defaultdict(list)
    for row in rows:
        if row.get("summary"):
            continue
        if "stage_native_parse_calls" not in row:
            raise ValueError("missing counted native parse entry calls")
        by_mode[row["workers"], row["mode"]].append(row)
    normalized = {}
    for (workers, name), trials in sorted(by_mode.items()):
        counts = {row["stage_native_parse_calls"] for row in trials}
        if len(counts) != 1:
            raise ValueError("nonreproducible native parse entry calls")
        count = counts.pop()
        attempts = trials[0]["attempts"]
        if any(row["attempts"] != attempts for row in trials):
            raise ValueError("inconsistent attempts in native parse trial")
        previous_count, previous_attempts = normalized.setdefault(name, (count, attempts))
        if count * previous_attempts != previous_count * attempts:
            raise ValueError("nonreproducible native parse calls across worker counts")
        yield {"native_parse_summary": True, "mode": name, "workers": workers,
               "native_parse_calls": count, "calls_per_attempt": count / attempts}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path, help="development-only article manifest")
    parser.add_argument("--mixed", type=Path, action="append", default=[])
    parser.add_argument("--repo", type=Path, default=WORKTREE)
    parser.add_argument("--lexbor", type=Path, required=True)
    parser.add_argument("--mode", nargs=3, action="append", required=True,
                        metavar=("LABEL", "REVISION", "STAGE"))
    parser.add_argument("--pair", nargs=2, action="append", required=True,
                        metavar=("LABEL", "REFERENCE"))
    parser.add_argument("--counted", action="store_true")
    parser.add_argument("--cycles", type=int, default=4)
    parser.add_argument("--repetitions", type=int, required=True)
    parser.add_argument("--cap", type=int, default=20)
    args = parser.parse_args()
    validate_modes(args.mode, args.pair, args.cycles, args.repetitions, args.cap)
    paths = cohort(args.manifest, args.mixed, args.cap)
    identity = cohort_summary(paths, [args.manifest, *args.mixed])
    probe_identity = {name: sha256file(PROBE_DIR / name) for name in PROBE_FILES}
    revisions = {name: resolve_revision(args.repo, rev) for name, rev, _ in args.mode}
    lexbor = args.lexbor.resolve(strict=True)
    with tempfile.TemporaryDirectory(prefix="scrubd-resource-binaries-") as tmp:
        archive = counted_archive(lexbor, Path(tmp) / "lexbor-counted.a") if args.counted else lexbor
        binaries = {}
        for sha in dict.fromkeys(revisions.values()):
            binary = Path(tmp) / sha
            build_binary(args.repo, sha, binary, archive, args.counted)
            binaries[sha] = binary
        modes = tuple(Mode(name, binaries[revisions[name]], stage, args.counted)
                      for name, _, stage in args.mode)
        print(json.dumps({**identity,
                          "revisions": revisions,
                          "implementations": {mode.name: mode.implementation for mode in modes},
                          "binary_sha256": {mode.name: sha256file(mode.binary) for mode in modes},
                          "probe_sources_sha256": probe_identity,
                          "lexbor_sha256": sha256file(lexbor),
                          "linked_lexbor_sha256": sha256file(archive),
                          "compiler": checked(["ldc2", "--version"], text=True).splitlines()[0],
                          "pairs": args.pair, "platform": platform.platform(),
                          "repetitions": args.repetitions, "cycles": args.cycles,
                          "gc_request_instrumented": args.counted}), flush=True)
        rows = []
        for row in benchmark(modes, paths, args.cycles, args.repetitions, (1, 4)):
            rows.append(row)
            print(json.dumps(row), flush=True)
        for row in comparisons(rows, args.pair):
            print(json.dumps(row), flush=True)
        if args.counted:
            for row in parse_summaries(rows):
                print(json.dumps(row), flush=True)
        # This check detects mutation of selected corpus bytes over the whole
        # campaign, without publishing row identities or paths.
        if cohort_summary(cohort(args.manifest, args.mixed, args.cap), [args.manifest, *args.mixed]) != identity:
            raise ValueError("development cohort changed")
        if {name: sha256file(PROBE_DIR / name) for name in PROBE_FILES} != probe_identity:
            raise ValueError("benchmark probe changed")


if __name__ == "__main__":
    main()
