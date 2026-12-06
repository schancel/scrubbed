#!/usr/bin/env python3
"""Post-v1.2.0 matched metadata profiles via the actual V3 stage; aggregates only."""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path
import subprocess

from evaluate_parallel_metadata import field_counts, literal
from evaluate_parallel_historical_metadata import LEGACY_VALIDATION, paired_intervals


def native(binary, options, cases, root, allowed_root):
    rows = []
    for start in range(0, len(cases), 16):
        batch = cases[start:start + 16]
        args = [str(binary), 'metadata', '{}', json.dumps(options)]
        for c in batch:
            p = root / c['path']
            if p.is_symlink() or not p.resolve().is_relative_to(allowed_root):
                raise ValueError('unsafe input path')
            if hashlib.sha256(p.read_bytes()).hexdigest() != c['sha256']:
                raise ValueError('private input hash mismatch')
            args.extend([str(p), c.get('final_url') or c.get('url') or 'opaque-record-key'])
        proc = subprocess.run(args, capture_output=True, check=True, timeout=300)
        for row in proc.stdout.splitlines():
            result = json.loads(row)
            docs = result.get('documents', [])
            status = result.get('status')
            if status == 'emitted' and len(docs) == 1:
                rows.append({**docs[0]['metadata'], '_status': 'emitted'})
            elif status != 'emitted' and not docs:
                rows.append({'_status': 'not-emitted'})
            else:
                raise ValueError('unexpected native metadata stage output')
    if len(rows) != len(cases):
        raise ValueError('native metadata cardinality mismatch')
    return rows


def evaluate(manifests, baseline, candidate, partition, source_identity=True, historical_root=None):
    options = {'source-url-from-record-key': True, 'include-source-identity': source_identity,
               'reconcile-source-evidence': True}
    groups = defaultdict(Counter)
    families = {}
    for manifest in manifests:
        raw = manifest.read_bytes()
        cases = json.loads(raw)
        labels = {c.get('partition') or (c.get('split') if historical_root else None) for c in cases}
        historical_validation = (historical_root and partition == "validation" and labels == {"heldout"}
                                 and hashlib.sha256(raw).hexdigest() in LEGACY_VALIDATION)
        if not cases or (labels != {partition} and not historical_validation):
            raise ValueError("partition mismatch")
        # Final requires the coordinator-owned frozen one-shot evaluator.
        if partition == 'final':
            raise ValueError('final forbidden')
        root = manifest.parent.resolve()
        allowed_root = historical_root.resolve() if historical_root else root
        if not root.is_relative_to(allowed_root):
            raise ValueError('manifest not in declared historical root')
        old = native(baseline, options, cases, root, allowed_root)
        off = native(candidate, options, cases, root, allowed_root)
        if old != off:
            raise ValueError('previous opt-in profile changed when new option disabled')
        base_default = native(baseline, {}, cases, root, allowed_root)
        candidate_default = native(candidate, {}, cases, root, allowed_root)
        new = native(candidate, {**options, 'reconcile-owned-metadata': True}, cases, root, allowed_root)
        if base_default != candidate_default:
            raise ValueError('default metadata profile changed')
        for c, prev, revised in zip(cases, old, new):
            lang = c.get('language') or 'unknown'
            typ = c.get('page_type') or 'unknown'
            name = c.get('publisher_family') or c.get('registrable_domain') or 'unknown'
            family = families.setdefault(name, 'family-' + str(len(families) + 1))
            prev_counts = field_counts(c, prev)
            revised_counts = field_counts(c, revised)
            for group in ('all', 'language:' + lang, 'type:' + typ, family):
                for mode, row, metric_counts in [('reference', prev, prev_counts), ('candidate', revised, revised_counts)]:
                    groups[(group, mode)]['pages'] += 1
                    groups[(group, mode)]['emitted'] += row['_status'] == 'emitted'
                    groups[(group, mode)]['not_emitted'] += row['_status'] != 'emitted'
                    groups[(group, mode)].update(metric_counts)
                for key in (prev.keys() | revised.keys()) - {'_status'}:
                    if literal(prev.get(key)) != literal(revised.get(key)):
                        groups[(group, 'paired')][key + ':changed'] += 1
                    if literal(prev.get(key)) and not literal(revised.get(key)):
                        groups[(group, 'paired')][key + ':became_missing'] += 1
                for metric in prev_counts.keys() | revised_counts.keys():
                    if not metric.endswith((':literal_exact', ':normalized_exact', ':day_exact')):
                        continue
                    if prev_counts[metric] and not revised_counts[metric]:
                        groups[(group, 'paired')][metric + ':loss'] += 1
                    elif revised_counts[metric] and not prev_counts[metric]:
                        groups[(group, 'paired')][metric + ':gain'] += 1
                groups[(group, 'paired')]['default_identical'] += 1
                groups[(group, 'paired')]['previous_profile_identical'] += 1
    rows = [dict(group=group, mode=mode, **v) for (group, mode), v in sorted(groups.items())]
    rows.append(dict(group="all", mode="family-uncertainty", metrics=uncertainty(rows)))
    return rows


def uncertainty(rows):
    """Paired 2,000-draw family bootstrap using equivalent-known denominators."""
    families = defaultdict(dict)
    for row in rows:
        if row["group"].startswith("family-") and row["mode"] in ("reference", "candidate"):
            families[row["group"]][row["mode"]] = row
    clusters = {}
    for name, modes in families.items():
        before, after = modes["reference"], modes["candidate"]
        cluster = {}
        for key in before.keys() | after.keys():
            if key.endswith(":literal_exact") or key.endswith(":normalized_exact"):
                denom = key.split(":")[0] + ":known"
            elif key.endswith(":day_exact"):
                denom = key.split(":")[0] + ":day_comparable"
            else:
                continue
            n = before.get(denom, 0)
            if n != after.get(denom, 0):
                raise ValueError("candidate changed known-gold denominator")
            if n:
                cluster[key] = (after.get(key, 0) - before.get(key, 0), n)
        clusters[name] = cluster
    return paired_intervals(clusters)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('manifests', nargs='+', type=Path)
    p.add_argument('--baseline', required=True, type=Path)
    p.add_argument('--candidate', required=True, type=Path)
    p.add_argument('--partition', required=True, choices=['dev', 'validation'])
    p.add_argument('--no-source-identity', action='store_true')
    p.add_argument('--historical-root', type=Path, help='explicit pre-existing benchmark root for split-labeled non-final inputs')
    args = p.parse_args()
    try:
        rows = evaluate(args.manifests, args.baseline, args.candidate, args.partition,
                        not args.no_source_identity, args.historical_root)
    except (ValueError, KeyError, OSError, subprocess.SubprocessError):
        raise SystemExit('private metadata evaluation failed; no case diagnostics') from None
    for row in rows:
        print(json.dumps(row, sort_keys=True))


if __name__ == '__main__':
    main()
