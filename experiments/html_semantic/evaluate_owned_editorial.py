#!/usr/bin/env python3
"""Evaluate only admitted development/validation article captures; aggregate only."""
from collections import Counter, defaultdict
import argparse, hashlib, json
from pathlib import Path
from run_followup_final import verify_case_bytes, article_metrics, aggregate_article, paired_article, buckets, article_primary
from evaluate_complete_threads import private_probe
from evaluate_structural_alignment import metrics as structural_metrics
from run_parallel_final import structures as source_structures

POLICIES = ('baseline', 'selected')

def evaluate(manifest, partition, binary, policies=POLICIES, prior_binary=None):
    policies = tuple(policies) + (('prior-semantic',) if prior_binary else ())
    root = manifest.parent.resolve()
    raw = manifest.read_bytes()
    cases = json.loads(raw)
    if partition not in ('dev','validation') or not cases or any(c.get('partition') != partition for c in cases):
        raise ValueError('unadmitted partition')
    cases = [c for c in cases if c.get('gold') and c.get('page_type') in ('article','statistical-release','civic','civic-notice','liveblog')]
    if not cases: raise ValueError('no article labels')
    # The older fixed semantic dev/validation reference manifests predate
    # per-record reference hashes. Snapshot those reference bytes once before
    # running; never create or admit an unsealed final manifest here.
    historical = manifest.resolve() == (Path.home()/'Library/Caches/scrubd-semantic-corpus-v1/labels'/f'{partition}.json').resolve()
    derived_reference_hashes = 0
    for c in cases:
        if not c.get('reference_sha256'):
            if not historical: raise ValueError('missing sealed reference hash')
            c['reference_sha256'] = hashlib.sha256((root/c['gold']).read_bytes()).hexdigest()
            derived_reference_hashes += 1
    groups = defaultdict(lambda: defaultdict(list)); structures = defaultdict(Counter); changes = Counter(); attempts = Counter()
    for start in range(0, len(cases), 32):
        batch = cases[start:start+32]
        for c in batch:
            if not historical: verify_case_bytes(c,root,False)
            else:
                # Historical fixed labels explicitly name existing absolute
                # benchmark-cache paths; allow only these known cache roots.
                cache = Path.home()/'Library/Caches'
                for name,digest in ((c['path'],c['sha256']),(c['gold'],c['reference_sha256'])):
                    p = Path(name)
                    if not p.is_absolute() or p.is_symlink() or not p.resolve().is_relative_to(cache.resolve()):
                        raise ValueError('historical source mismatch')
                    first = p.resolve().relative_to(cache.resolve()).parts[0]
                    if not (first == 'scrubd-bench' or first.startswith('scrubd-bench-asian.')) or hashlib.sha256(p.read_bytes()).hexdigest()!=digest:
                        raise ValueError('historical source mismatch')
        paths = [root/c['path'] for c in batch]
        rows0 = None
        for policy in policies:
            rows,_ = private_probe(
                [str(prior_binary)] if policy == 'prior-semantic' else [str(binary),policy], paths)
            if policy == 'prior-semantic':
                for row in rows:
                    row['text'] = article_primary(row)[0].get('text','')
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
                       'historical_reference_hashes_derived':derived_reference_hashes,
                       **aggregate_article(rows),**structures[policy]}
            else: yield {'policy':policy,'group':g,**aggregate_article(rows)}
        if policy != policies[0]:
            for g,base in sorted(groups[policies[0]].items()):
                yield {'pair':[policies[0],policy],'group':g,**paired_article(base,groups[policy][g])}

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('manifest',type=Path);p.add_argument('--partition',required=True,choices=['dev','validation']);p.add_argument('--binary',required=True,type=Path);p.add_argument('--policy',action='append',choices=POLICIES)
    p.add_argument('--prior-semantic-binary',type=Path)
    a=p.parse_args()
    try:
        for row in evaluate(a.manifest,a.partition,a.binary,a.policy or POLICIES,a.prior_semantic_binary): print(json.dumps(row,sort_keys=True))
    except (OSError,ValueError,RuntimeError,KeyError):raise SystemExit('private evaluation failed; source diagnostics withheld') from None
if __name__=='__main__':main()
