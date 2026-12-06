#!/usr/bin/env python3
"""Verify and render aggregate native resource campaign receipts to Markdown."""
import argparse
import json
from pathlib import Path
import re

from followup_resource_evaluation import sha256file
from verify_parallel_resource_campaign import read, verify, verified_summaries


def checked_receipt(directory):
    receipts = [directory / name for name in ("resource-success.json", "resource-complete-with-parity-failure.json")
                if (directory / name).is_file()]
    if len(receipts) != 1:
        raise ValueError("missing or conflicting resource receipt")
    receipt = json.loads(receipts[0].read_text())
    plan_path = directory / "resource-plan.json"
    if sha256file(plan_path) != receipt["plan_sha256"]:
        raise ValueError("resource plan digest mismatch")
    plan = json.loads(plan_path.read_text())
    if any(plan[key] != receipt[key] for key in ("candidate", "mask")):
        raise ValueError("receipt runtime/mask differs from plan")
    for name, digest in receipt["artifact_sha256"].items():
        if not re.fullmatch(r"[a-z0-9.-]+", name) or sha256file(directory / name) != digest:
            raise ValueError("artifact digest mismatch")
    return plan, receipt


def pair(a, b, field, divisor=1, digits=3):
    return f"{a[field]/divisor:.{digits}f}/{b[field]/divisor:.{digits}f}"


def campaign_rows(directory, name):
    ordinary = read(directory / f"{name}-normal.jsonl")
    counted = read(directory / f"{name}-counted.jsonl")
    parity = verify(ordinary, counted)
    receipt = json.loads((directory / f"{name}-parity.json").read_text())
    # Verify recomputed instrumented parity, not only the previously saved
    # bool. Additional artifact digest fields are separately checked.
    if any(receipt[key] != value for key, value in parity.items()):
        raise ValueError("campaign verification result differs from receipt")
    return ordinary, counted, parity


def write_table(directory, name, mode_specs):
    ordinary, counted, parity = campaign_rows(directory, name)
    normal = verified_summaries(ordinary)
    costs = verified_summaries(counted)
    parses = {(r["mode"], r["workers"]): r for r in counted if r.get("native_parse_summary")}
    print(f"### {name}")
    print()
    print(f"Timed attempts: ordinary {parity['ordinary_timed_attempts']:,}; counted {parity['counted_timed_attempts']:,}.")
    print()
    print("| Mode | p50 ms 1/4 | p95 ms 1/4 | docs/s 1/4 | Peak RSS MiB 1/4 | Native parses/attempt | GC bytes/doc 1/4 | GC alloc req/doc 1/4 |")
    print("|---|---:|---:|---:|---:|---:|---:|---:|")
    for mode, _, stage in mode_specs:
        a, b = normal[mode, 1], normal[mode, 4]
        c, d = costs[mode, 1], costs[mode, 4]
        parse = parses[mode, 1]["calls_per_attempt"]
        print(f"| {mode} | {pair(a,b,'p50_ns',1e6)} | {pair(a,b,'p95_ns',1e6)} | "
              f"{pair(a,b,'docs_per_second_with_verifier',digits=0)} | {pair(a,b,'rss_bytes',2**20,1)} | "
              f"{parse:.3f} | {pair(a,b,'stage_gc_bytes_per_doc',digits=0)} | "
              f"{c['stage_gc_alloc_requests']/c['attempts']:.1f}/{d['stage_gc_alloc_requests']/d['attempts']:.1f} |")
    print()
    print("Output and allocator normalization (one-worker medians; native requests/bytes are from separate counted binary):")
    print()
    print("| Mode | Emitted / quarantined / rejected | Output bytes/attempt | Native alloc requests/attempt | Native realloc requests/attempt | Native requested bytes/attempt | Ordinary GC cycles 1/4 |")
    print("|---|---:|---:|---:|---:|---:|---:|")
    for mode, _, _ in mode_specs:
        a, b, c = normal[mode, 1], normal[mode, 4], costs[mode, 1]
        print(f"| {mode} | {a['emitted']:.0f}/{a['quarantined']:.0f}/{a['rejected']:.0f} | "
              f"{a['output_bytes']/a['attempts']:.0f} | "
              f"{c['stage_lexbor_alloc_requests']/c['attempts']:.1f} | "
              f"{c['stage_lexbor_realloc_requests']/c['attempts']:.1f} | "
              f"{c['stage_lexbor_requested_bytes']/c['attempts']:.0f} | "
              f"{a['gc_cycles']:.0f}/{b['gc_cycles']:.0f} |")
    print()
    comparisons = {(r["mode"], r["reference"], r["workers"]): r for r in ordinary if r.get("comparison")}
    print("| Candidate/reference | Matched p95 ratio 1/4 | Throughput ratio 1/4 | RSS ratio 1/4 | Stage GC bytes/doc ratio 1/4 | Content/metadata/failed parity |")
    print("|---|---:|---:|---:|---:|---|")
    for candidate, reference in ordinary[0]["pairs"]:
        a, b = (comparisons[candidate, reference, w] for w in (1, 4))
        def ratio(key):
            return f"{a['paired_ratios'][key]['median']:.3f}/{b['paired_ratios'][key]['median']:.3f}"
        fields = ("cohort_content_sha256_equal", "cohort_metadata_values_sha256_equal", "cohort_failed_payload_sha256_equal")
        values = [("yes" if a[k] and b[k] else "no") for k in fields]
        print(f"| {candidate}/{reference} | {ratio('p95_ns')} | {ratio('docs_per_second_with_verifier')} | "
              f"{ratio('rss_bytes')} | {ratio('stage_gc_bytes_per_doc')} | {' / '.join(values)} |")
    print()
    print("Stage latency by parser-visible size (p50/p95 ms, one-worker; same cohort per mode):")
    print()
    size_buckets = tuple(sorted(ordinary[0]["size_counts"]))
    print("| Mode | " + " | ".join(size_buckets) + " |")
    print("|---|" + "---:|" * len(size_buckets))
    for mode, _, _ in mode_specs:
        metrics = normal[mode, 1]["size_metrics"]
        values = [f"{metrics[b]['p50_ns']/1e6:.3f}/{metrics[b]['p95_ns']/1e6:.3f}" for b in size_buckets]
        print(f"| {mode} | " + " | ".join(values) + " |")
    print()
    return parity["ordinary_timed_attempts"], parity["counted_timed_attempts"]


def write_profiles(directory, receipt):
    if "core-selector-profile.json" in receipt["artifact_sha256"]:
        result = json.loads((directory / "core-selector-profile.json").read_text())
        if not result["ordinary_event_parity"]:
            raise ValueError("selector profile lacks ordinary event parity")
        print("### Direct compiler entry counts")
        print()
        print(f"One-worker compiler-profile builds include preflight verification + timed pass; {result['cohort']} documents x2.")
        print()
        print("| Mode | Pruning calls | Sibling-index calls | Consent-index calls |")
        print("|---|---:|---:|---:|")
        for mode, row in result["modes"].items():
            counts = row["entry_counts_including_verification_pass"]
            print(f"| {mode} | {counts['selectedContentTreeWithSiblings']} | {counts['linkSiblings']} | {counts['consentOverlayIndex']} |")
        print()
    if "core-wall-stack-profile.json" in receipt["artifact_sha256"]:
        result = json.loads((directory / "core-wall-stack-profile.json").read_text())
        if not result["ordinary_event_parity"]:
            raise ValueError("wall profile lacks ordinary event parity")
        print("### Native wall-stack observations")
        print()
        print("Approximate overlapping allocator/copy stack observations, not call counts or byte totals.")
        print()
        print("| Mode | Stage observations | Largest three phase categories | Allocator-stack samples | Copy-stack samples |")
        print("|---|---:|---|---:|---:|")
        for mode, row in result["modes"].items():
            total = row["stage_stack_observations"]
            phases = sorted(row["phase_observations"].items(), key=lambda p: p[1], reverse=True)[:3]
            text = ", ".join(f"{phase} {count/total:.1%}" for phase, count in phases)
            print(f"| {mode} | {total:,} | {text} | {sum(row['allocator_stack_observations'].values()):,} | "
                  f"{sum(row['copy_stack_observations'].values()):,} |")
        print()


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("directory", type=Path)
    args = p.parse_args()
    plan, receipt = checked_receipt(args.directory)
    print("## Exact integrated native resource campaign")
    print()
    print(f"Frozen candidate `{plan['candidate']}`; previous evidence runtime `{plan['reference']}`; sequential reference `{plan['prior']}`.")
    print(f"Enabled evaluation mask {plan['mask']}; {plan['cohort']} hash-verified development-only inputs, size buckets {plan['size_counts']}.")
    print("Ordinary actual stage latency; throughput includes deterministic event verification; process peak RSS includes full runtime.")
    print("Matched same-block ratios are medians across complete balanced rotations; absolute wall latency may reflect other host work.")
    print(f"Prior-option whole event parity: {'PASS' if receipt['all_required_gates'] else 'FAIL'} (same-stage emitted/failed identities).")
    print()
    totals = [0, 0]
    for name, campaign in plan["campaigns"].items():
        for i, n in enumerate(write_table(args.directory, name, campaign["modes"])):
            totals[i] += n
    print(f"Total timed attempts: {totals[0]:,} ordinary + {totals[1]:,} counted = {sum(totals):,}.")
    print()
    write_profiles(args.directory, receipt)


if __name__ == "__main__":
    main()
