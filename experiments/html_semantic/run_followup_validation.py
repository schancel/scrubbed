#!/usr/bin/env python3
"""Four-way prospective validation campaign, never admits sealed final inputs."""
import argparse
import json
import os
from pathlib import Path
import subprocess

from run_followup_final import BASE, ARTICLE, LABELS, pin, build, sha, evaluate_once, read_sealed_manifest


ARTICLE_VALIDATION_SHA='510f15d9ccdbb59cd0c80dd43192d60a3ec5e4affb72b1ca455f35213626659d'
MIXED_VALIDATION_SHA='f66d695fd393c2bea25f0975823ee04f95bc131e606815a6701bfd50ca063693'


def validation_cases(manifest,mixed,cache_root,expected_sha):
    rows=read_sealed_manifest(manifest,expected_sha)
    if not rows or any(r.get('partition')!='validation' for r in rows):
        raise ValueError('only validation partitions are accepted')
    root=manifest.resolve().parent
    selected=[]
    def checked(name):
        p=(root/name).resolve(strict=True)
        if not p.is_relative_to(cache_root):raise ValueError('validation file outside private cache')
        return p
    for row in rows:
        if not mixed and row.get('page_type')!='article':continue
        if mixed and row.get('discussion_scope')!='complete-visible-capture':raise ValueError('complete mixed validation required')
        row=dict(row);p=checked(row['path'])
        if sha(p)!=row['sha256']:raise ValueError('validation source SHA mismatch')
        row['path']=str(p)
        if mixed:
            docs=[]
            for d in row['documents']:
                d=dict(d);gp=checked(d['gold']);d['reference_sha256']=sha(gp);d['gold']=str(gp);docs.append(d)
            row['documents']=docs
        else:
            gp=checked(row['gold']);row['gold']=str(gp);row['reference_sha256']=sha(gp)
        selected.append(row)
    if not selected:raise ValueError('empty validation selection')
    return selected


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--article-validation',type=Path,required=True)
    p.add_argument('--mixed-validation',type=Path,required=True)
    p.add_argument('--discussion-commit',required=True);p.add_argument('--combined-commit',required=True)
    p.add_argument('--lexbor',type=Path,required=True);p.add_argument('--out',type=Path,required=True)
    a=p.parse_args()
    if not all(len(x)==40 and x==pin(x) for x in (a.discussion_commit,a.combined_commit)):
        p.error('exact full commit IDs required')
    cache=Path.home().joinpath('Library/Caches').resolve();out=a.out.resolve()
    if not out.is_relative_to(cache):p.error('private validation output must be in user cache')
    os.umask(0o077);out.mkdir(mode=0o700,parents=False,exist_ok=False)
    articles=validation_cases(a.article_validation,False,cache,ARTICLE_VALIDATION_SHA)
    mixed=validation_cases(a.mixed_validation,True,cache,MIXED_VALIDATION_SHA)
    # Provenance snapshot records absolute file paths privately only; outputs
    # are aggregate and no record-level native prediction data is written.
    (out/'validation-inputs.json').write_text(json.dumps({'articles':articles,'mixed':mixed},ensure_ascii=False))
    commits=dict(zip(LABELS,(pin(BASE),pin(ARTICLE),a.discussion_commit,a.combined_commit)))
    lexbor=a.lexbor.resolve(strict=True)
    bins={label:build(label,commit,label in ('discussion-only','combined'),out,lexbor) for label,commit in commits.items()}
    evidence={'commits':commits,'binary_sha256':{label:sha(binary) for label,binary in bins.items()},'inputs_sha256':sha(out/'validation-inputs.json'),
              'article_rows':len(articles),'mixed_rows':len(mixed),'partition':'validation',
              'source_manifest_hashes':[ARTICLE_VALIDATION_SHA,MIXED_VALIDATION_SHA]}
    (out/'freeze.json').write_text(json.dumps(evidence,indent=2))
    for name,cases,is_mixed in [('articles',articles,False),('mixed',mixed,True)]:
        with (out/(name+'.jsonl')).open('x') as f:
            for row in evaluate_once(cases,cache,bins,is_mixed):f.write(json.dumps(row)+'\n')
    (out/'SUCCESS.json').write_text(json.dumps({**evidence,'reports':{p.name:sha(p) for p in out.glob('*.jsonl')}},indent=2))
    print(json.dumps({'status':'complete','article_rows':len(articles),'mixed_rows':len(mixed),'commits':commits}))
if __name__=='__main__':
    try:main()
    except (OSError,ValueError,RuntimeError,subprocess.SubprocessError):raise SystemExit('private validation campaign failed; no record-level diagnostics emitted') from None
