#!/usr/bin/env python3
"""Compare actual released selected source maps to source-only diagnostics.

Development and explicitly historical nonfinal regression only. This does not
award accuracy for unselected whole-source grids, infer ownership or expose
source/private output rows; independent source labels are scored separately.
"""
from __future__ import annotations
import argparse, collections, hashlib, json, subprocess
from pathlib import Path
from evaluate_selected_table_repair import native
from run_followup_final import article_primary
from evaluate_ownership_projection import evidence_metrics

STRUCTURE_OPTIONS={
    'owned-editorial':True,'include-region-evidence':True,
    'repair-source-table-headers':True,'include-document-support':True,
    'include-primary-column-support':True,
}
FULL_OPTIONS={
    **STRUCTURE_OPTIONS,'annotate-source-metadata':True,'include-alternates':True,
    'include-discussion-graph':True,'recover-fragmented-editorial':True,
    'recover-unclassified-editorial':True,'generalize-alternates':True,
    'generalize-structured-alternates':True,'generalize-discussion':True,
    'reconcile-source-evidence':True,'preserve-join-controls':True,
}


def evaluate(manifest,expected_sha,baseline,source_probe,full=False,historical=False):
    root=manifest.parent.resolve()
    raw=manifest.read_bytes()
    if hashlib.sha256(raw).hexdigest()!=expected_sha:
        raise ValueError('manifest mismatch')
    cases=json.loads(raw)
    if not cases or any(c.get('partition') not in (('dev','validation') if historical else ('dev',)) for c in cases):
        raise ValueError('unadmitted partition')
    totals=collections.Counter();omissions=collections.Counter();panel_candidates=collections.Counter()
    gold=collections.Counter()
    for start in range(0,len(cases),12):
        batch=cases[start:start+12]
        rows=native(baseline,FULL_OPTIONS if full else STRUCTURE_OPTIONS,batch,root)
        p=subprocess.run([str(source_probe),*[str(root/c['path']) for c in batch]],
                         capture_output=True,timeout=300,check=True)
        physical=[json.loads(x) for x in p.stdout.splitlines()]
        if len(rows)!=len(physical) or len(rows)!=len(batch):raise ValueError('response length mismatch')
        for c,row,sources in zip(batch,rows,physical):
            d,_=article_primary(row);evidence=d.get('ownership-region:v1') or {}
            tables={t['tableNode']:t for t in evidence.get('tables',[])}
            totals.update(pages=1,projected_tables=len(tables))
            if set(tables)-{table['node'] for table in sources}:
                raise ValueError('selected source table missing from exact source diagnostic')
            if c.get('structure') is not None:gold.update(evidence_metrics(c['structure'],evidence))
            for table in sources:
                t=tables.get(table['node'])
                if t is None:
                    if not table['hidden'] and table['panelState']!='none':
                        panel_candidates[table['panelState']]+=1
                    continue
                totals['selected_source_tables']+=1
                totals['complete']+=t['status']=='complete'
                totals['selected_unknown_geometry']+=t['status']!='complete'
                retained={a['cellNode'] for a in t['anchors']}
                for cell in table['cells']:
                    if cell['node'] in retained:continue
                    omissions[tuple((k,cell[k]) for k in ('tag','scope','sourceGroup','hidden','hasText',
                                                          'hasId','hasHeaders','singleSlot'))]+=1
    return {'manifest_sha256':expected_sha,'full_profile':full,'totals':dict(totals),
            'omitted_source_cells':[dict(fields=dict(key),count=n) for key,n in sorted(omissions.items())],
            'unselected_source_declared_panel_tables':dict(panel_candidates),
            'independent_selected_grid_gold':dict(gold)}


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('manifest',type=Path)
    p.add_argument('--expected-sha256',required=True)
    p.add_argument('--baseline',required=True,type=Path)
    p.add_argument('--source-probe',required=True,type=Path)
    p.add_argument('--full-profile',action='store_true')
    p.add_argument('--historical-regression',action='store_true')
    a=p.parse_args()
    try:
        print(json.dumps(evaluate(a.manifest,a.expected_sha256,a.baseline,a.source_probe,
                                  a.full_profile,a.historical_regression),sort_keys=True))
    except (OSError,ValueError,KeyError,TypeError,subprocess.SubprocessError):
        raise SystemExit('private diagnosis failed; source details withheld') from None
