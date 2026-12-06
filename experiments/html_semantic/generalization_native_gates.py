#!/usr/bin/env python3
"""Build exact immutable runtime and exercise authored native + released-shape CLI gates.

No release artifact is published. No corpus data is admitted. The ordinary
and counted resource regressions execute actual registered native stages.
"""
import argparse
from io import BytesIO
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile

from generalization_resource_modes import flags_for_mask, post_flags_for_mask
from followup_resource_evaluation import sha256file
from parallel_resource_campaign import (
    PROBE_DIR, PROBE_FILES, WORKTREE, build_binary, counted_archive, checked, resolve_revision,
)

RESOURCE_TESTS = (
    "test_parallel_resource_campaign",
    "test_followup_resource_evaluation",
    "test_followup_stack_profile",
    "test_generalization_selector_profile",
    "test_generalization_refactor",
    "test_generalization_resource_modes",
    "test_generalization_resource_plan",
    "test_post_release_resource_modes",
    "test_post_release_resource_plan",
)
NATIVE_CONFIGS = (
    ("html-ownership-split", ()),
    ("html-ownership-split", ("--fused",)),
    ("html-ownership-split", ("--fused", "--source-identity", "--structure-all")),
    ("html-ownership-split", ("--ownership-all", "--source-identity", "--structure-all")),
    ("html-discussion-split", ("--source-identity", "--structure-all")),
)
CLI_CONFIGS = (
    ("html-ownership-split", ()),
    ("html-ownership-split", ("--fused",)),
    ("html-ownership-split", ("--fused", "--structure-all")),
    ("html-ownership-split", ("--ownership-all", "--structure-all")),
    ("html-discussion-split", ("--structure-all",)),
    ("html-semantic-split", ()),
)


def archive_revision(repo, revision, output):
    archive = checked(["git", "-C", str(repo), "archive", "--format=tar", revision])
    with tarfile.open(fileobj=BytesIO(archive)) as contents:
        contents.extractall(output, filter="data")


def command(args, **kwargs):
    # Some toolchain failures contain temporary directories. Expose a
    # bounded failure label rather than paths, build output or arguments.
    try:
        return subprocess.run(args, capture_output=True, text=True, timeout=1800,
                              check=True, **kwargs)
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        raise ValueError(f"native gate command failed ({type(error).__name__})") from None


def test_count(report):
    match = re.search(r"^Ran (\d+) tests? in ", report, re.M)
    if not match or not re.search(r"^OK\s*$", report, re.M):
        raise ValueError("resource test suite incomplete, skipped or failed")
    count = int(match[1])
    if count < 38:  # 34 previous resource tests + 2 released one-to-one shared-parser tests
        raise ValueError("missing resource gate coverage")
    return count


def resource_tests(ordinary, counted):
    env = os.environ.copy()
    for key in ("SCRUBD_FOLLOWUP_PROBE", "SCRUBD_PARALLEL_SOURCE_PROBE",
                "SCRUBD_PARALLEL_STRUCTURE_PROBE", "SCRUBD_PARALLEL_JOIN_PROBE",
                "SCRUBD_ARCH_OWNERSHIP_PROBE"):
        env[key] = str(ordinary)
    for key in ("SCRUBD_FOLLOWUP_COUNTED_PROBE", "SCRUBD_PARALLEL_PARSE_PROBE",
                "SCRUBD_ARCH_COUNTED_PROBE"):
        env[key] = str(counted)
    report = command([sys.executable, "-m", "unittest", *RESOURCE_TESTS], cwd=PROBE_DIR, env=env)
    count = test_count(report.stdout + "\n" + report.stderr)
    return {"suite": list(RESOURCE_TESTS), "tests": count, "passed": count, "skipped": 0,
            "binary_sha256": sha256file(ordinary), "counted_binary_sha256": sha256file(counted)}


def native_checks(source, native, lexbor, mask, post_mask=None):
    probe = PROBE_DIR / "followup_ownership_probe.d"
    command(["ldc2", "-O2", "-gline-tables-only", "-preview=dip1000",
             "-Isource", f"-I{WORKTREE}", "-i", "-d-version=FollowupDiscussionStage",
             f"-of={native}", str(probe), str(lexbor)], cwd=source)
    configs = list(NATIVE_CONFIGS)
    if mask:
        configs.append(("html-ownership-split", ("--ownership-all", "--source-identity",
                        "--structure-all", f"--generalized-mask={mask}")))
    if post_mask is not None:
        configs.append(("html-ownership-split", ("--ownership-all", "--source-identity", "--structure-all", f"--post-mask={post_mask}")))
    result = []
    for stage, flags in configs:
        report = command([str(native), stage, *flags])
        checks = json.loads(report.stdout.splitlines()[-1])
        if not all(checks[key] is True for key in (
                "replay", "lineage", "article_exact_same_mode_bare", "article_exact_mutation",
                "real_minhash", "editorial_metadata", "atomic_cancellation",
                "malformed_next_source", "released_source_ownership")):
            raise ValueError("native ownership compatibility proof incomplete")
        result.append({"stage": stage, "flags": list(flags), "result": checks,
                       "binary_sha256": sha256file(native)})
    return result


def positive_checks(source, binary, lexbor, mask):
    if not mask:
        return {"mask": 0, "positive_stage_checks": {}}
    probe = PROBE_DIR / "generalization_positive_probe.d"
    command(["ldc2", "-O2", "-gline-tables-only", "-preview=dip1000",
             "-Isource", f"-I{WORKTREE}", "-i", f"-of={binary}", str(probe), str(lexbor)], cwd=source)
    report = command([str(binary), str(mask)])
    result = json.loads(report.stdout.splitlines()[-1])
    expected = {flag: True for flag in flags_for_mask(mask)}
    if result != {"mask": mask, "positive_stage_checks": expected}:
        raise ValueError("new option positive actual stage evidence missing")
    return {**result, "binary_sha256": sha256file(binary)}


def cli_checks(source, output, mask, post_mask=None, retained_cli=None):
    binary = output / "normal-cli"
    hook = output / "manifest-hook-cli"
    env = os.environ.copy()
    env.pop("DFLAGS", None)
    command(["dub", "build", "--compiler=ldc2", "--build=release"], cwd=source, env=env)
    shutil.copy2(source / "scrubbed", binary)
    env["DFLAGS"] = "-d-version=ManifestCliHarness"
    command(["dub", "build", "--compiler=ldc2", "--build=release", "--force"], cwd=source, env=env)
    shutil.copy2(source / "scrubbed", hook)
    if sha256file(binary) == sha256file(hook):
        raise ValueError("manifest hook binary lacks distinct test harness")
    shared_script = PROBE_DIR.parent / "html_main_content" / "check_shared_parse_cli.py"
    shared_report = command([sys.executable, str(shared_script), str(binary)])
    shared = json.loads(shared_report.stdout)
    if (shared.get("stages") != 2 or shared.get("success_cli_runs") != 8 or
            shared.get("selector_quarantine_cli_runs") != 4 or not shared.get("parity_verified")):
        raise ValueError("released shared-parser CLI compatibility gate incomplete")
    shared["binary_sha256"] = sha256file(binary)
    configs = list(CLI_CONFIGS)
    if mask:
        configs.append(("html-ownership-split", ("--ownership-all", "--structure-all",
                        f"--generalized-mask={mask}")))
    if post_mask is not None:
        configs.append(("html-ownership-split", ("--ownership-all", "--structure-all", f"--post-mask={post_mask}")))
    result = []
    for stage, flags in configs:
        report = command([sys.executable, str(PROBE_DIR / "check_followup_stage_cli.py"), str(binary),
                          "--manifest-hook", str(hook), "--stage", stage, *flags])
        checks = report.stdout.splitlines()
        if not any("CLI split, option contract, ordinary collision refusal, manifest/journal replay, terminal guard, JSONL refusal: PASS"
                   in line for line in checks):
            raise ValueError("CLI compatibility proof missing completion marker")
        if not any("manifest crash after first child publication, explicit retry: PASS" in line
                   for line in checks):
            raise ValueError("CLI compatibility proof missing manifest crash marker")
        if not any("v4 common-stage inventory" in line for line in checks):
            raise ValueError("CLI compatibility proof missing V4 marker")
        result.append({"stage": stage, "flags": list(flags), "checks": checks,
                      "binary_sha256": sha256file(binary), "hook_sha256": sha256file(hook)})
    if retained_cli is not None:
        shutil.copy2(binary, retained_cli)
    return result, shared


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("revision")
    p.add_argument("--repo", type=Path, default=WORKTREE)
    p.add_argument("--lexbor", type=Path, required=True)
    p.add_argument("--generalized-mask", type=int, default=0)
    p.add_argument("--post-mask", type=int)
    p.add_argument("--retain-cli", type=Path)
    args = p.parse_args()
    if args.post_mask is not None:
        post_flags_for_mask(args.post_mask)
    if args.retain_cli is not None and args.retain_cli.exists():
        p.error("retained CLI path must not exist")
    flags = flags_for_mask(args.generalized_mask)
    revision = resolve_revision(args.repo, args.revision)
    lexbor = args.lexbor.resolve(strict=True)
    with tempfile.TemporaryDirectory(prefix="scrubd-gen-native-gates-") as tmp:
        output = Path(tmp)
        source = output / "runtime"
        source.mkdir()
        archive_revision(args.repo, revision, source)
        ordinary = output / "resource-normal"
        counted = output / "resource-counted"
        build_binary(args.repo, revision, ordinary, lexbor, False)
        build_binary(args.repo, revision, counted, counted_archive(lexbor, output / "counted.a"), True)
        harness = (*PROBE_FILES, "followup_ownership_probe.d", "generalization_positive_probe.d",
                   "check_followup_stage_cli.py",
                   "generalization_resource_modes.py", "generalization_selector_profile.py",
                   "verify_generalization_refactor.py", "generalization_native_gates.py",
                   "run_generalization_resource_campaign.py", "verify_parallel_resource_campaign.py",
                   "parallel_resource_campaign.py", "followup_resource_evaluation.py", "followup_stack_profile.py",
                   "../html_main_content/check_shared_parse_cli.py",
                   *(name + ".py" for name in RESOURCE_TESTS))
        result = {"runtime": revision, "generalized_mask": args.generalized_mask,
                  "generalized_flags": flags, "post_mask": args.post_mask, "lexbor_sha256": sha256file(lexbor),
                  "harness_source_sha256": {name: sha256file(PROBE_DIR / name) for name in harness}}
        result["resource"] = resource_tests(ordinary, counted)
        result["native"] = native_checks(source, output / "native-ownership", lexbor, args.generalized_mask, args.post_mask)
        result["positive"] = positive_checks(source, output / "native-positive", lexbor, args.generalized_mask)
        result["cli"], result["shared_cli"] = cli_checks(source, output, args.generalized_mask, args.post_mask, args.retain_cli)
        if result["harness_source_sha256"] != {name: sha256file(PROBE_DIR / name) for name in harness}:
            raise ValueError("native gate harness sources changed during execution")
        result["all_passed"] = True
        print(json.dumps(result))


if __name__ == "__main__":
    main()
