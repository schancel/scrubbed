#!/usr/bin/env python3
"""Run private development/validation editorial comparisons, aggregate only."""
from collections import defaultdict,Counter
from pathlib import Path
import argparse,json,subprocess
from run_followup_final import verify_case_bytes, article_metrics, aggregate_article,paired_article,buckets
from evaluate_complete_threads import private_probe

def evaluate(manifest,partition,modes):
    root=manifest.parent.resolve(); cases=json.loads(manifest.read_bytes())
    if partition not in ('dev','validation') or not cases or any(c.get('partition')!=partition for c in cases):
        raise ValueError('unadmitted partition')
    all_groups=defaultdict(lambda:defaultdict(list));out_text={}
    for label,binary in modes:
        out_text[label]=[]
        for start in range(0,len(cases),32):
            batch=cases[start:start+32]
            for c in batch:verify_case_bytes(c,root,False)
            rows,_=private_probe([binary],[root/c['path'] for c in batch])
            for c,row in zip(batch,rows):
                family=c.get('publisher_family') or c['registrable_domain']
                m=article_metrics(c,row,root,c)
                out_text[label].append(row.get('text') or '')
                for g in buckets(c,root):all_groups[label][g].append((family,m))
        for g,rs in sorted(all_groups[label].items()):yield dict(mode=label,group=g,domains=len({d for d,_ in rs}),**aggregate_article(rs))
    base=modes[0][0]
    for label,_ in modes[1:]:
        for g,rs in sorted(all_groups[base].items()):yield dict(pair=[base,label],group=g,**paired_article(rs,all_groups[label][g]))
        yield dict(pair=[base,label],changed_outputs=sum(x!=y for x,y in zip(out_text[base],out_text[label])))

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('manifest',type=Path);p.add_argument('--partition',required=True,choices=['dev','validation']);p.add_argument('--mode',action='append',required=True,nargs=2)
    a=p.parse_args()
    try:
        for row in evaluate(a.manifest,a.partition,a.mode):print(json.dumps(row,sort_keys=True))
    except (OSError,ValueError,RuntimeError,subprocess.SubprocessError):raise SystemExit('private validation evaluation failed; no source diagnostics') from None
if __name__=='__main__':main()
