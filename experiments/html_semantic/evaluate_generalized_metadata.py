#!/usr/bin/env python3
"""Aggregate-only paired replay of explicit source metadata using actual V3 stages."""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path
import subprocess

from evaluate_parallel_metadata import field_counts, literal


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
    options = {'source-url-from-record-key': True, 'include-source-identity': source_identity}
    groups = defaultdict(Counter)
    families = {}
    for manifest in manifests:
        cases = json.loads(manifest.read_bytes())
        if not cases or any((c.get('partition') or (c.get('split') if historical_root else None)) != partition for c in cases):
            raise ValueError('partition mismatch')
        # Final requires the coordinator-owned frozen one-shot evaluator.
        if partition == 'final':
            raise ValueError('final forbidden')
        root = manifest.parent.resolve()
        allowed_root = historical_root.resolve() if historical_root else root
        if not root.is_relative_to(allowed_root):
            raise ValueError('manifest not in declared historical root')
        old = native(baseline, options, cases, root, allowed_root)
        off = native(candidate, options, cases, root, allowed_root)
        new = native(candidate, {**options, 'reconcile-source-evidence': True}, cases, root, allowed_root)
        if old != off:
            raise ValueError('disabled option changed metadata output')
        for c, prev, revised in zip(cases, old, new):
            lang = c.get('language') or 'unknown'
            typ = c.get('page_type') or 'unknown'
            name = c.get('publisher_family') or c.get('registrable_domain') or 'unknown'
            family = families.setdefault(name, 'family-' + str(len(families) + 1))
            for group in ('all', 'language:' + lang, 'type:' + typ, family):
                for mode, row in [('reference', prev), ('candidate', revised)]:
                    groups[(group, mode)]['pages'] += 1
                    groups[(group, mode)]['emitted'] += row['_status'] == 'emitted'
                    groups[(group, mode)]['not_emitted'] += row['_status'] != 'emitted'
                    groups[(group, mode)].update(field_counts(c, row))
                for key in (prev.keys() | revised.keys()) - {'_status'}:
                    if literal(prev.get(key)) != literal(revised.get(key)):
                        groups[(group, 'paired')][key + ':changed'] += 1
                    if literal(prev.get(key)) and not literal(revised.get(key)):
                        groups[(group, 'paired')][key + ':became_missing'] += 1
                groups[(group, 'paired')]['default_identical'] += 1
    return [dict(group=group, mode=mode, **v) for (group, mode), v in sorted(groups.items())]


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
