#!/usr/bin/env python3
"""Paired actual registered-stage evaluation on approved development only.

The native probe emits private source text; this harness consumes it in
memory and reports aggregate metrics only. Independent custody evaluates
blind/final separately; this script explicitly denies those partitions.
"""
import argparse
from collections import Counter
import json
from pathlib import Path
import subprocess

from run_followup_final import read_sealed_manifest, verify_case_bytes, sha
from evaluate_complete_threads import metrics, aggregate, paired_ci


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--probe', type=Path, required=True)
    ap.add_argument('--manifest', type=Path, required=True)
    ap.add_argument('--seal', required=True)
    args = ap.parse_args()
    cases = read_sealed_manifest(args.manifest, args.seal)
    if not cases or any(c.get('partition') != 'dev' or
            c.get('discussion_scope') != 'complete-visible-capture' for c in cases):
        raise ValueError('approved complete development cases only')
    root = args.manifest.resolve().parent
    location_args = []
    for c in cases:
        verify_case_bytes(c, root, True)
        location_args.extend([str(root / c['path']), c.get('final_url') or c['url']])
    options = {'annotate-source-metadata': True,
               'include-discussion-graph': True, 'generalize-discussion': True}
    summaries = {}
    metrics_by_mode = []
    for mode in ('released_profile', 'additional_profile'):
        current = dict(options)
        if mode == 'additional_profile':
            current['generalize-conventional-discussion'] = True
        raw = subprocess.check_output([str(args.probe.resolve()), 'ownership',
                                        json.dumps(current), '{}', *location_args])
        outputs = [json.loads(x) for x in raw.splitlines()]
        if len(outputs) != len(cases):
            raise ValueError('probe/corpus count mismatch')
        rows = []
        graph = Counter()
        for c, out in zip(cases, outputs):
            rows.append((c['publisher_family'], metrics(c, out, 'markdown')))
            for doc in out.get('documents', []):
                if doc['type'] not in ('discussion', 'forum'):
                    continue
                g = doc.get('discussion-graph:v1') or {}
                graph['regions'] += 1
                graph['missing_or_invalid'] += not g or g.get('status') == 'invalid'
                for v in g.get('vertices', []):
                    graph['vertices'] += 1
                    graph['explicit_bodies'] += bool(v.get('explicitBody'))
                    graph['source_ids'] += bool(v.get('sourceId'))
                    graph['outside_bodies'] += bool(v.get('outsideBodyText'))
        metrics_by_mode.append(rows)
        summaries[mode] = {'metrics': aggregate(rows), 'graph': dict(graph)}
    families = len(set(c['publisher_family'] for c in cases))
    difference = paired_ci(*metrics_by_mode)
    if families < 2:
        difference['ci95'] = None
        difference['interval_unavailable'] = 'fewer than two independent publisher families'
    print(json.dumps({'manifest_sha256': args.seal, 'probe_sha256': sha(args.probe),
                      'pages': len(cases), 'families': families,
                      'profiles': summaries, 'paired': difference}, sort_keys=True))


if __name__ == '__main__':
    main()
