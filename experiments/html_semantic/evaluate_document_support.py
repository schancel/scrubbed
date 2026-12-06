#!/usr/bin/env python3
"""Native support region ablation (development or already-consumed regression only)."""
from __future__ import annotations
import argparse, collections, hashlib, json, subprocess
from pathlib import Path
from run_followup_final import article_primary, article_metrics, aggregate_article, paired_article, buckets, visible_markdown, words
from evaluate_selected_table_repair import native, BASE_OPTIONS
from evaluate_ownership_projection import evidence_metrics

MODES={
  'baseline':BASE_OPTIONS,
  'native-landmark':{**BASE_OPTIONS,'include-document-support':True},
  'structural-column':{**BASE_OPTIONS,'include-document-support':True,'include-primary-column-support':True},
}


def evaluate(manifest,baseline,candidate,historical=False):
    root=manifest.parent.resolve()
    payload=manifest.read_bytes();cases=json.loads(payload)
    if not cases or any(c.get('partition') not in (('dev','validation') if historical else ('dev',)) for c in cases):
        raise ValueError('unadmitted partition')
    families=sorted({c['publisher_family'] for c in cases})
    family_ids={f:'family:'+str(i).zfill(2) for i,f in enumerate(families,1)}
    groups={m:collections.defaultdict(list) for m in MODES}
    grids={m:collections.defaultdict(collections.Counter) for m in MODES}
    changes={m:collections.defaultdict(collections.Counter) for m in MODES if m!='baseline'}
    for at in range(0,len(cases),16):
        batch=cases[at:at+16]
        rows={m:native(baseline if m=='baseline' else candidate,flags,batch,root) for m,flags in MODES.items()}
        for i,c in enumerate(batch):
            family=c['publisher_family']
            a,_=article_primary(rows['baseline'][i])
            old=a.get('ownership-region:v1') or {}
            old_nodes={x['node']:x for x in old.get('structuralNodes',[])}
            old_tables={x['tableNode']:x for x in old.get('tables',[])}
            base_words=words(visible_markdown(a.get('text','')))
            for mode in MODES:
                doc,_=article_primary(rows[mode][i])
                evidence=doc.get('ownership-region:v1') or {}
                for k in set(buckets(c,root))|{family_ids[family]}:
                    groups[mode][k].append((family,article_metrics(c,rows[mode][i],root,c)))
                    if c.get('structure') is not None:
                        grids[mode][k].update(evidence_metrics(c['structure'],evidence))
                    if mode=='baseline':continue
                    found_nodes={x['node']:x for x in evidence.get('structuralNodes',[])}
                    found_tables={x['tableNode']:x for x in evidence.get('tables',[])}
                    lost=sum((base_words-words(visible_markdown(doc.get('text','')))).values())
                    changed=a.get('text')!=doc.get('text')
                    stat=changes[mode][k]
                    stat.update(pages=1,changed_pages=changed,prior_visible_tokens_lost=lost,
                       baseline_structure_lost=sum(found_nodes.get(n)!=v for n,v in old_nodes.items()),
                       baseline_tables_changed=sum(found_tables.get(n)!=v for n,v in old_tables.items()),
                       new_table_roots=len(set(found_tables)-set(old_tables)),
                       same_metadata_pages=a.get('metadata')==doc.get('metadata'),
                       classification_changed=a.get('type')!=doc.get('type') or a.get('selection')!=doc.get('selection'))
    for mode in MODES:
        for group,r in sorted(groups[mode].items()):
            yield dict(mode=mode,group=group,manifest_sha256=hashlib.sha256(payload).hexdigest(),
                families=len({f for f,_ in r}),**aggregate_article(r),grid=dict(grids[mode][group]))
    for mode in changes:
        for group,base in sorted(groups['baseline'].items()):
            yield dict(pair=['baseline',mode],group=group,**paired_article(base,groups[mode][group]),
                       evidence=dict(changes[mode][group]))


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('manifest',type=Path)
    p.add_argument('--baseline',required=True,type=Path)
    p.add_argument('--candidate',required=True,type=Path)
    p.add_argument('--historical-regression',action='store_true')
    a=p.parse_args()
    try:
        for result in evaluate(a.manifest,a.baseline,a.candidate,a.historical_regression):
            print(json.dumps(result,sort_keys=True))
    except (OSError,ValueError,KeyError,TypeError,subprocess.SubprocessError):
        raise SystemExit('private native comparison failed; source details withheld') from None
