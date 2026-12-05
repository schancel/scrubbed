#!/usr/bin/env python3
"""Evaluate only admitted development/validation article captures; aggregate only."""
from collections import Counter, defaultdict
import argparse, hashlib, json
from pathlib import Path
from run_followup_final import verify_case_bytes, article_metrics, aggregate_article, paired_article, buckets
from evaluate_complete_threads import private_probe
from evaluate_structural_alignment import metrics as structural_metrics
from run_parallel_final import structures as source_structures

POLICIES = ('baseline', 'supporting', 'adjacent', 'explicit','figure-alt','section','empty-figure','siblings','main')

def evaluate(manifest, partition, binary, policies=POLICIES):
    root = manifest.parent.resolve()
    raw = manifest.read_bytes()
    cases = json.loads(raw)
    if partition not in ('dev','validation') or not cases or any(c.get('partition') != partition for c in cases):
        raise ValueError('unadmitted partition')
    cases = [c for c in cases if c.get('gold') and c.get('page_type') in ('article','statistical-release','civic','civic-notice','liveblog')]
    if not cases: raise ValueError('no article labels')
    groups = defaultdict(lambda: defaultdict(list)); structures = defaultdict(Counter); changes = Counter(); attempts = Counter()
    for start in range(0, len(cases), 32):
        batch = cases[start:start+32]
        for c in batch: verify_case_bytes(c,root,False)
        paths = [root/c['path'] for c in batch]
        rows0 = None
        for policy in policies:
            rows,_ = private_probe([str(binary),policy], paths)
            if len(rows)!=len(batch): raise ValueError('wrong output count')
            if rows0 is None: rows0 = rows
            for c,row,base in zip(batch,rows,rows0):
                family = c.get('publisher_family') or c['registrable_domain']
                m = article_metrics(c,row,root,c)
                changes[policy] += row.get('text') != base.get('text')
                attempts[policy] += bool(row.get('selected'))
                for g in buckets(c,root): groups[policy][g].append((family,m))
                if source_structures(c):
                    structures[policy].update(structural_metrics(source_structures(c),row.get('text','')))
    for policy in policies:
        for g,rows in sorted(groups[policy].items()):
            if g == 'all':
                yield {'policy':policy,'group':g,'manifest_sha':hashlib.sha256(raw).hexdigest(),
                       'attempted_expansions':attempts[policy],'changed_outputs':changes[policy],
                       **aggregate_article(rows),**structures[policy]}
            else: yield {'policy':policy,'group':g,**aggregate_article(rows)}
        if policy != policies[0]:
            for g,base in sorted(groups[policies[0]].items()):
                yield {'pair':[policies[0],policy],'group':g,**paired_article(base,groups[policy][g])}

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('manifest',type=Path);p.add_argument('--partition',required=True,choices=['dev','validation']);p.add_argument('--binary',required=True,type=Path);p.add_argument('--policy',action='append',choices=POLICIES)
    a=p.parse_args()
    try:
        for row in evaluate(a.manifest,a.partition,a.binary,a.policy or POLICIES): print(json.dumps(row,sort_keys=True))
    except (OSError,ValueError,RuntimeError,KeyError):raise SystemExit('private evaluation failed; source diagnostics withheld') from None
if __name__=='__main__':main()
