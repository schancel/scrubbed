#!/usr/bin/env python3
"""Aggregate evidence-only grid evaluation, independent DOM gold. No final mode.

Source coordinates are credited only for body-corresponding tables and for
complete source grids. The whole-tree diagnostic is separate from editorial
selection and must never be scored as an editorial candidate. Raw probe rows
and source labels are local only and never printed.
"""
import argparse
import collections
import hashlib
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / 'html_main_content'))
from evaluate_structural_alignment import (norm, source_table, correspondence_weight,
    correspondence, ordered_pairs, metrics, private_probe, paired_intervals)


def source_evidence(table):
    if table['status'] != 'complete':
        return {'cells': {}, 'shape': None, 'spans': {}, 'incomplete': True,
                'observed_text': [norm(a['text']) for a in table['anchors'] if norm(a['text'])]}
    cells, spans = {}, {}
    for a in table['anchors']:
        at = a['row'], a['column']
        if None in at or at in spans:
            raise ValueError('invalid complete source anchors')
        if norm(a['text']): cells[at] = norm(a['text'])
        # Keep source-declared span vs effective row-group geometry separate.
        spans[at] = a['declaredRowSpan'], a['declaredColumnSpan'], a['header']
    return {'cells': cells, 'shape': (table['rows'], table['columns']),
            'spans': spans, 'incomplete': False, 'observed_text': list(cells.values())}


def gold_grid(table):
    result = source_table(table)
    result['spans'] = {(c['row'], c['column']): (c.get('rowspan',1),c.get('colspan',1),c['header'])
                       for row in table['rows'] for c in row}
    return result


def evidence_metrics(structure, evidence):
    gold = [gold_grid(t) for t in structure.get('tables', [])]
    outputs = [source_evidence(t) for t in (evidence or {}).get('tables', [])]
    result = collections.Counter(pages=1)
    result['projected'] = bool(evidence)
    result['table_reference'] = len(gold)
    result['table_output'] = len(outputs)
    result['source_grid_complete'] = sum(not o['incomplete'] for o in outputs)
    result['source_grid_unknown'] = sum(o['incomplete'] for o in outputs)
    result['cell_reference'] = sum(len(t['cells']) for t in gold)
    result['cell_output'] = sum(len(o['observed_text']) for o in outputs)
    result['source_anchor_reference'] = sum(len(t['spans']) for t in gold)
    # Incomplete outputs may correspond by retained text, but cannot earn
    # coordinates. This distinguishes missing geometry from unrelated tables.
    def weight(g,o):
        if not o['incomplete']:
            return correspondence_weight(g,o)
        overlap = sum((collections.Counter(g['cells'].values()) & collections.Counter(o['observed_text'])).values())
        return overlap if overlap and 2*overlap >= max(len(g['cells']),len(o['observed_text'])) else 0
    pairs = ordered_pairs(gold,outputs,weight)
    result['table_corresponding'] = len(pairs)
    for gi,oi in pairs:
        g,o = gold[gi],outputs[oi]
        if o['incomplete']:
            # Corresponding retained text survives independently of the
            # unknown coordinate system; do not credit any positions.
            result['cell_corresponding'] += sum((collections.Counter(g['cells'].values()) &
                collections.Counter(o['observed_text'])).values())
            continue
        result['cell_corresponding'] += correspondence(g,o)
        result['cell_anchor_exact'] += sum(o['cells'].get(k)==v for k,v in g['cells'].items())
        result['table_shape_exact'] += g['shape']==o['shape']
        result['table_grid_exact'] += g['shape']==o['shape'] and g['cells']==o['cells']
        result['source_span_exact'] += sum(o['spans'].get(k)==v and g['cells'].get(k)==o['cells'].get(k)
                                          for k,v in g['spans'].items())
        result['source_full_grid_exact'] += (g['shape']==o['shape'] and g['cells']==o['cells'] and g['spans']==o['spans'])
    return result


def run(manifest, expected_sha, partition, binary):
    raw = manifest.read_bytes()
    if hashlib.sha256(raw).hexdigest() != expected_sha:
        raise ValueError('private manifest digest mismatch')
    rows = json.loads(raw)
    if partition not in ('dev','validation') or any(x.get('partition') != partition for x in rows):
        raise ValueError('only homogeneous dev and validation cohorts admitted')
    if not rows or not all(c.get('structure') is not None and c.get('source_xpaths') for c in rows):
        raise ValueError('independent source structure annotation required')
    paths = [manifest.parent / c['path'] for c in rows]
    if any(hashlib.sha256(p.read_bytes()).hexdigest()!=c['sha256'] for p,c in zip(paths,rows)):
        raise ValueError('private HTML bytes changed')
    out = private_probe([str(binary)],paths)
    modes=('markdown','selected-evidence','whole-diagnostic')
    aggregate={m:collections.Counter() for m in modes}
    domain=collections.defaultdict(lambda:{m:collections.Counter() for m in modes})
    families=set()
    for c,r in zip(rows,out):
        families.add(c['publisher_family'])
        measured={
            'markdown':metrics([c['structure']],r['markdown']),
            'selected-evidence':evidence_metrics(c['structure'],r['selected']),
            'whole-diagnostic':evidence_metrics(c['structure'],r['whole']),
        }
        for m,x in measured.items():
            aggregate[m].update(x)
            domain[c['publisher_family']][m].update(x)
    return {'partition':partition,'manifest_sha256':expected_sha,'pages':len(rows),'families':len(families),
            'modes':{m:dict(v) for m,v in aggregate.items()},
            'paired_family':paired_intervals(domain,'markdown','selected-evidence')}

if __name__ == '__main__':
    p=argparse.ArgumentParser()
    p.add_argument('manifest',type=pathlib.Path)
    p.add_argument('--expected-manifest-sha256',required=True)
    p.add_argument('--partition',choices=['dev','validation'],required=True)
    p.add_argument('--probe',type=pathlib.Path,required=True)
    a=p.parse_args()
    try:
        print(json.dumps(run(a.manifest,a.expected_manifest_sha256,a.partition,a.probe),sort_keys=True))
    except (ValueError, RuntimeError, OSError):
        raise SystemExit('private evidence evaluation failed; details withheld') from None
