#!/usr/bin/env python3
"""Actual extractor->MinHash comparison, aggregate only, dev manifests only."""
import argparse
from collections import Counter
from io import BytesIO
import json
from pathlib import Path
import subprocess
import tarfile
import tempfile

from followup_resource_evaluation import cohort, cohort_summary, sha256file
from parallel_resource_campaign import PROBE_DIR, WORKTREE, checked, resolve_revision


def build(repo, revision, directory, lexbor):
    source = directory / revision
    source.mkdir()
    archive = checked(["git", "-C", str(repo), "archive", "--format=tar", revision, "source"])
    with tarfile.open(fileobj=BytesIO(archive)) as tar:
        tar.extractall(source, filter="data")
    exe = source / "fingerprint-probe"
    checked(["ldc2", "-O2", "-gline-tables-only", "-preview=dip1000", "-Isource", f"-I{WORKTREE}", "-i",
             f"-of={exe}", str(PROBE_DIR / "post_release_fingerprint_probe.d"), str(lexbor)], cwd=source)
    return exe


def invoke(exe, mode, inputs):
    raw = checked([str(exe), mode, *map(str, inputs)], text=True)
    rows = [json.loads(line) for line in raw.splitlines()]
    assert len(rows) == len(inputs)
    return rows


def compare(ref, cand):
    result = Counter()
    roles = Counter()
    for prior, current in zip(ref, cand, strict=True):
        assert prior["input"] == current["input"]
        result["input_same"] += 1
        if prior == current:
            result["exact_all_events_including_signatures"] += 1
        for row in prior["emitted"]:
            roles["prior:" + row["role"]] += 1
        for row in current["emitted"]:
            roles["candidate:" + row["role"]] += 1
        if prior["failures"] == current["failures"]:
            result["failure_count_same"] += 1
        a = [r for r in prior["emitted"] if r["role"] == "article"]
        b = [r for r in current["emitted"] if r["role"] == "article"]
        if a or b:
            result["sources_with_article_either"] += 1
        if [r["content"] for r in a] == [r["content"] for r in b] and (a or b):
            result["sources_with_exact_article_bytes"] += 1
            assert [r["signature"] for r in a] == [r["signature"] for r in b]
            result["exact_article_bytes_signature_invariant"] += 1
        elif a or b:
            result["sources_with_article_bytes_or_count_changed"] += 1
        # Compatibility fallback is a primary extraction result, but is
        # not source-owned article authority. Keep this denominator distinct.
        a_primary = [r for r in prior["emitted"] if r["role"] in ("article", "other")]
        b_primary = [r for r in current["emitted"] if r["role"] in ("article", "other")]
        if a_primary or b_primary:
            result["sources_with_article_or_fallback_either"] += 1
            if [r["content"] for r in a_primary] == [r["content"] for r in b_primary]:
                assert [r["signature"] for r in a_primary] == [r["signature"] for r in b_primary]
                result["sources_exact_article_or_fallback_bytes_signature_invariant"] += 1
            else:
                result["sources_article_or_fallback_bytes_or_count_changed"] += 1
        # For any same emitted bytes, even if role/child order changed, the
        # native byte-shingle signature must be invariant. Never infer
        # semantic equivalence from matching signature alone.
        same_bytes = {r["content"]: r["signature"] for r in prior["emitted"]}
        for row in current["emitted"]:
            if row["content"] in same_bytes:
                assert row["signature"] == same_bytes[row["content"]]
                result["same_content_event_signature_invariant"] += 1
    return {"counts": dict(result), "roles": dict(roles)}


def main():
    p = argparse.ArgumentParser()
    p.add_argument("manifest", type=Path)
    p.add_argument("--mixed", action="append", type=Path, default=[])
    p.add_argument("--reference", required=True)
    p.add_argument("--candidate", required=True)
    p.add_argument("--mask", type=int, required=True)
    p.add_argument("--lexbor", type=Path, required=True)
    p.add_argument("--repo", type=Path, default=WORKTREE)
    a = p.parse_args()
    reference = resolve_revision(a.repo, a.reference)
    candidate = resolve_revision(a.repo, a.candidate)
    inputs = cohort(a.manifest, a.mixed, 40)
    identity = cohort_summary(inputs, [a.manifest, *a.mixed])
    with tempfile.TemporaryDirectory(prefix="scrubd-fingerprint-runtime-") as tmp:
        ref, cand = [build(a.repo, r, Path(tmp), a.lexbor) for r in (reference, candidate)]
        mode_pairs = [("old", "ownership-gen-source-0", "ownership-gen-source-0"),
                      ("mask511", "ownership-gen-source-511", "ownership-gen-source-511"),
                      ("full", "ownership-gen-source-511", f"ownership-post-source-{a.mask}")]
        results = {}
        for label, oldmode, newmode in mode_pairs:
            old, new = invoke(ref, oldmode, inputs), invoke(cand, newmode, inputs)
            assert old == invoke(ref, oldmode, inputs) and new == invoke(cand, newmode, inputs)
            results[label] = compare(old, new)
            if label == "old":
                assert results[label]["counts"]["exact_all_events_including_signatures"] == len(inputs)
        print(json.dumps({"reference": reference, "candidate": candidate, "mask": a.mask, "cohort": identity,
                          "binary_sha256": {"reference": sha256file(ref), "candidate": sha256file(cand)},
                          "native_signature_stage": True, "pairs": results, "repeat_verified": True}))


if __name__ == "__main__":
    main()
