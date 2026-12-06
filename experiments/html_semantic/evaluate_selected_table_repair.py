#!/usr/bin/env python3
"""Private native ablation; only aggregate developer/historical nonfinal evidence."""
from __future__ import annotations
import argparse, collections, hashlib, json, subprocess
from pathlib import Path
from run_followup_final import verify_case_bytes, article_primary, article_metrics, aggregate_article, paired_article, buckets
from evaluate_ownership_projection import evidence_metrics

BASE_OPTIONS={'owned-editorial':True,'include-region-evidence':True}
REPAIR_OPTIONS={**BASE_OPTIONS,'repair-source-table-headers':True}


def native(binary, options, cases, root):
    command=[str(binary),'ownership',json.dumps(options),'{}']
    for c in cases:
        verify_case_bytes(c,root,False)
        command.extend((str(root/c['path']),c.get('final_url') or c.get('url') or 'offline-regression-source'))
    p=subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=300, check=True)
    rows=[json.loads(x) for x in p.stdout.splitlines()]
    if len(rows)!=len(cases):
        raise ValueError('native response count mismatch')
    return rows


def evaluate(manifest, baseline, candidate, historical=False):
    root=manifest.parent.resolve()
    payload=manifest.read_bytes()
    cases=json.loads(payload)
    if not cases or any(c.get('partition') not in (('dev','validation') if historical else ('dev',)) for c in cases):
        raise ValueError('unadmitted partition')
    groups={x:collections.defaultdict(list) for x in ('baseline','candidate')}
    grids={x:collections.defaultdict(collections.Counter) for x in groups}
    changes=collections.defaultdict(collections.Counter)
    for at in range(0,len(cases),16):
        batch=cases[at:at+16]
        rows={
            'baseline':native(baseline,BASE_OPTIONS,batch,root),
            'candidate':native(candidate,REPAIR_OPTIONS,batch,root),
        }
        for i,c in enumerate(batch):
            family=c['publisher_family']
            a,b=[article_primary(rows[m][i])[0] for m in groups]
            old=a.get('ownership-region:v1') or {}
            new=b.get('ownership-region:v1') or {}
            for key in ('role','ownerRoot','selection'):
                if old and new and old.get(key)!=new.get(key):
                    raise ValueError('repair unexpectedly changed source classification/root')
            old_tables=old.get('tables',[])
            new_tables=new.get('tables',[])
            if len(old_tables)!=len(new_tables):
                raise ValueError('repair unexpectedly changed selected table identity')
            added=0
            for x,y in zip(old_tables,new_tables):
                if x['tableNode']!=y['tableNode']:
                    raise ValueError('repair changed selected table identity')
                ya={n['cellNode']:n for n in y['anchors']}
                for node in x['anchors']:
                    replacement=ya.get(node['cellNode'])
                    if replacement is None or any(replacement[k]!=node[k] for k in ('cellNode','rowNode','rowGroupNode','declaredRowSpan','declaredColumnSpan','text','header','ownedTextComplete')):
                        raise ValueError('repair removed or mutated a baseline table anchor')
                added+=len(y['anchors'])-len(x['anchors'])
            for g in buckets(c,root):
                changes[g]['changed_pages']+=a.get('text')!=b.get('text')
                changes[g]['new_anchors']+=added
                changes[g]['same_metadata_pages']+=a.get('metadata')==b.get('metadata')
                changes[g]['pages']+=1
                for mode,doc in [('baseline',a),('candidate',b)]:
                    groups[mode][g].append((family,article_metrics(c,rows[mode][i],root,c)))
                    if c.get('structure') is not None:
                        grids[mode][g].update(evidence_metrics(c['structure'],doc.get('ownership-region:v1')))
    for mode in groups:
        for g,r in sorted(groups[mode].items()):
            yield dict(mode=mode,group=g,manifest_sha256=hashlib.sha256(payload).hexdigest(),
                families=len({f for f,_ in r}),**aggregate_article(r),grid=dict(grids[mode][g]))
    for g,base in sorted(groups['baseline'].items()):
        yield dict(pair=['baseline','candidate'],group=g,**paired_article(base,groups['candidate'][g]),
                   evidence=dict(changes[g]))


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('manifest',type=Path)
    p.add_argument('--baseline',required=True,type=Path)
    p.add_argument('--candidate',required=True,type=Path)
    p.add_argument('--historical-regression',action='store_true')
    a=p.parse_args()
    try:
        for row in evaluate(a.manifest,a.baseline,a.candidate,a.historical_regression):
            print(json.dumps(row,sort_keys=True))
    except (OSError,ValueError,KeyError,TypeError,subprocess.SubprocessError):
        raise SystemExit('private native comparison failed; source details withheld') from None
