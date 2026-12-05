#!/usr/bin/env python3
"""One sealed four-way final quality campaign, using actual V3 Markdown stages.

No candidate selection, threshold search or source identities in reports. The
article and mixed reserves are verified before any extraction. Native runtime
performance is measured separately by the performance workstream; the legacy
mixed adapter additionally extracts its old bounded comments channel solely
for quality comparison.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
import os
from pathlib import Path
import random
import subprocess
import sys
import tarfile

from lxml import html
from corpus_verify import verify
from evaluate_complete_threads import metrics as thread_metrics, aggregate as thread_aggregate, paired_ci as thread_ci, private_probe
from evaluate_general_pages import visible_markdown
from evaluate_partial_replies import norm
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'html_main_content'))
from compare_corpus import score, words
from evaluate_structure import features

HERE=Path(__file__).resolve().parent
REPO=HERE.parents[1]
BASE='9781f210c10af8adc7ce6fde159676425d81dae3'
ARTICLE='84344ee3862d6742e554e5ad23b634e78e825b62'
EXPECTED_ARTICLE_RESERVE='10b4d258afa7cd74af6efcc40a4d61524a0ceb6fc302f2cb2444c6c8121513b4'
EXPECTED_MIXED_RESERVE='b254fbb674705b9941d3836fc993d814508d1a71f7a00ee01dcb99d1faa2e83c'
LABELS=('legacy','article-only','discussion-only','combined')


def sha(path):
    h=hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda:f.read(1024*1024),b''):h.update(chunk)
    return h.hexdigest()


def checked_bytes(root,name,digest):
    root=root.resolve()
    p=root/name
    if p.is_symlink() or not p.resolve().is_relative_to(root) or sha(p)!=digest:
        raise ValueError('sealed source/reference mismatch')


def verify_case_bytes(c,root,mixed):
    checked_bytes(root,c['path'],c['sha256'])
    if mixed:
        for doc in c['documents']:checked_bytes(root,doc['gold'],doc['reference_sha256'])
    else:checked_bytes(root,c['gold'],c['reference_sha256'])


def read_sealed_manifest(manifest,expected):
    raw=manifest.read_bytes()
    if hashlib.sha256(raw).hexdigest()!=expected:raise ValueError('sealed manifest mismatch')
    return json.loads(raw)


def verify_mixed(manifest,expected):
    rows=read_sealed_manifest(manifest,expected); root=manifest.resolve().parent
    if not rows or any(r.get('partition')!='final' or r.get('discussion_scope')!='complete-visible-capture' for r in rows):
        raise ValueError('complete sealed final required')
    for r in rows:verify_case_bytes(r,root,True)
    return {'manifest_sha256':expected,'rows':len(rows),'domains':len({r['registrable_domain'] for r in rows}),
            'publisher_families':len({r['publisher_family'] for r in rows}),'verified_source_bytes':True}


def git(args):
    return subprocess.check_output(['git','-C',str(REPO),*args],text=True).strip()


def pin(ref):
    commit=git(['rev-parse',ref+'^{commit}'])
    if len(commit)!=40:raise ValueError('invalid commit')
    return commit


def build(label,commit,independent,out,lexbor):
    source=out/(label+'-source');source.mkdir()
    archive=out/(label+'.tar')
    with archive.open('xb') as f:subprocess.run(['git','-C',str(REPO),'archive',commit],stdout=f,check=True)
    with tarfile.open(archive) as tf:tf.extractall(source,filter='data')
    archive.unlink()
    binary=out/(label+'-probe')
    args=['ldc2','-O2','-preview=dip1000','-I'+str(source/'source'),'-i','-of='+str(binary)]
    if independent:args.append('-d-version=FollowupDiscussionStage')
    args.extend([str(HERE/'followup_quality_probe.d'),str(lexbor)])
    with (out/(label+'.build.log')).open('xb') as log:
        subprocess.run(args,cwd=source,stdout=log,stderr=subprocess.STDOUT,timeout=900,check=True)
    return binary


def article_primary(row):
    if 'documents' not in row:
        return {'text':row.get('text','')},0
    eligible=[d for d in row['documents'] if d['type']=='article' or d.get('selection')=='compatibility-fallback']
    # A forum-only or discussion-only misroute is not editorial recovery.
    return eligible[0] if eligible else {},max(0,len(eligible)-1)


def block_retention(reference,observed):
    gold=[words(p) for p in reference.splitlines() if words(p)]
    out=Counter();cursor=0
    for i,g in enumerate(gold):
        region=('begin','middle','end')[min(2,3*i//len(gold))]
        n=sum(g.values())
        out['reference_blocks']+=1;out[region+'_reference_blocks']+=1
        def hit(p):return sum((g&p).values())/n>=.90
        out['retained_blocks']+=any(hit(p) for p in observed)
        for j in range(cursor,len(observed)):
            if hit(observed[j]):
                out['ordered_retained_blocks']+=1;out[region+'_ordered_retained_blocks']+=1
                cursor=j+1;break
    return out


def source_structure(case,target,root,visible,actual_counts):
    # Structure is only claimed for direct DOM-labeled editorial cases. The
    # text-annotated ISPRAS dataset has no independent rich-structure gold.
    paths=target.get('source_xpaths')
    if not paths:return Counter()
    raw=(root/case['path']).read_bytes()
    page=html.fromstring(raw,parser=html.HTMLParser(encoding='utf-8',no_network=True))
    gold=Counter();caption_hits=0; seen=set()
    roles={'p':'paragraph','blockquote':'quote','li':'list_item','table':'table','tr':'table_row','img':'image','pre':'code'}
    for xpath in paths:
        selected=page.xpath(xpath)
        if len(selected)!=1:raise ValueError('gold article source selection lost uniqueness')
        for n in selected[0].iter():
            if n in seen or not isinstance(n.tag,str):continue
            seen.add(n)
            role='heading' if n.tag in ('h1','h2','h3','h4','h5','h6') else roles.get(n.tag)
            if role:gold[role]+=1
            if n.tag=='figcaption' or 'wp-caption-text' in n.get('class','').split():
                text=norm(' '.join(n.itertext()))
                if text:gold['caption']+=1;caption_hits+=text in norm(visible)
    out=Counter(rich_gold_pages=1)
    for role,count in gold.items():
        out['structure_gold:'+role]+=count
        out['structure_count_overlap:'+role]+=caption_hits if role=='caption' else min(count,actual_counts[role])
        if role!='caption':out['structure_output:'+role]+=actual_counts[role]
    return out


def article_metrics(case,row,root,target):
    reference=(root/target['gold']).read_text(encoding='utf-8')
    document,extra=article_primary(row)
    text=document.get('text','')
    visible=visible_markdown(text)
    ref,obs=words(reference),words(visible)
    common=sum((ref&obs).values());p,r,f=score(ref,visible)
    metrics=Counter(pages=1,p_sum=p,r_sum=r,f1_sum=f,reference_tokens=sum(ref.values()),output_tokens=sum(obs.values()),
                    overlap=common,nonempty=bool(visible),extra_editorial_documents=extra,
                    zero_overlap_nonempty=bool(visible) and bool(ref) and not common,
                    low_precision_nonempty=bool(visible) and bool(ref) and p<.1)
    counts,blocks=features(text)
    metrics.update(block_retention(reference,blocks))
    metrics.update(source_structure(case,target,root,visible,counts))
    predicted=document.get('metadata') or {}
    for key,value in (case.get('metadata') or {}).items():
        if value not in (None,'') and isinstance(value,str):
            metrics['metadata_expected:'+key]+=1
            metrics['metadata_exact:'+key]+=norm(value)==norm(predicted.get(key))
            metrics['metadata_emitted:'+key]+=bool(predicted.get(key))
    return metrics


def aggregate_article(rows):
    m=Counter()
    for _,r in rows:m.update(r)
    n=m['pages'];overlap=m['overlap'];ref=m['reference_tokens'];obs=m['output_tokens']
    return {**m,'macro_precision':m['p_sum']/n,'macro_recall':m['r_sum']/n,'macro_f1':m['f1_sum']/n,
            'micro_precision':overlap/max(1,obs),'micro_recall':overlap/max(1,ref),
            'micro_f1':2*overlap/max(1,ref+obs),'successful_extractions':m['nonempty']}


def paired_article(base,candidate,draws=5000):
    if len(base)!=len(candidate):raise ValueError('article cohort changed across ablations')
    blocks=defaultdict(list)
    for (d,b),(d2,c) in zip(base,candidate):
        if d!=d2:raise ValueError('domain order changed across ablations')
        blocks[d].append(c['f1_sum']-b['f1_sum'])
    groups=list(blocks.values());flat=[x for g in groups for x in g]
    rng=random.Random(20261205);scores=[]
    for _ in range(draws):
        sample=[x for g in rng.choices(groups,k=len(groups)) for x in g]
        scores.append(sum(sample)/len(sample))
    scores.sort()
    return {'article_macro_f1_delta':sum(flat)/len(flat),'domains':len(groups),
            'pages':len(flat),'ci95':[scores[int(.025*draws)],scores[int(.975*draws)-1]],'draws':draws}


def buckets(c,root):
    size=(root/c['path']).stat().st_size
    return ('all','lang:'+str(c.get('language')),'type:'+str(c.get('page_type')),
            'size:'+('<64KiB' if size<65536 else '<1MiB' if size<1048576 else '>=1MiB'))


def evaluate_once(cases,root,binaries,mixed=False):
    article_groups=defaultdict(lambda:defaultdict(list))
    thread_groups=defaultdict(lambda:defaultdict(list))
    for start in range(0,len(cases),32):
        batch=cases[start:start+32];paths=[root/c['path'] for c in batch]
        for label in LABELS:
            mode='discussion' if label in ('discussion-only','combined') else 'legacy-mixed' if mixed else 'article'
            for c in batch:verify_case_bytes(c,root,mixed)
            result,_=private_probe([str(binaries[label]),mode],paths)
            for c,row in zip(batch,result):
                family=c.get('publisher_family') or c['registrable_domain']
                target=next((d for d in c['documents'] if d['type']=='article'),None) if mixed else c
                if target is not None:
                    m=article_metrics(c,row,root,target)
                    for group in buckets(c,root):article_groups[label][group].append((family,m))
                if mixed:
                    mt=thread_metrics(c,row,default_format="markdown")
                    for group in buckets(c,root):thread_groups[label][group].append((family,mt))
    for channel,groups,aggregate,paired in [('editorial',article_groups,aggregate_article,paired_article),
                                            ('discussion',thread_groups,thread_aggregate,thread_ci)]:
        if not groups:continue
        for label in LABELS:
            for group,rows in sorted(groups[label].items()):yield {'channel':channel,'tool':label,'group':group,**aggregate(rows)}
        for x,y in [('legacy','article-only'),('legacy','discussion-only'),('legacy','combined'),('article-only','combined'),('discussion-only','combined')]:
            for group,rows in sorted(groups[x].items()):
                other=groups[y][group];interval=paired(rows,other)
                if interval is not None:yield {'channel':channel,'group':group,'pair':[x,y],**interval}


def admit_final(frozen,ledger_root=None):
    # Canonical user-owned ledger keyed by the two sealed manifest identities,
    # not by input/copy/output paths. CLI callers cannot choose a different
    # ledger location. Same-user deletion remains an explicit operator action,
    # not protection against a malicious local account owner.
    if ledger_root is None:
        ledger_root=Path.home()/'Library/Caches/scrubd-followup-private/final-run-admissions'
    ledger_root.mkdir(mode=0o700,parents=True,exist_ok=True)
    key=hashlib.sha256(('\n'.join(frozen['input_seals'])).encode()).hexdigest()
    with (ledger_root/(key+'.json')).open('x') as f:json.dump(frozen,f,indent=2)


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--real',type=Path,required=True);p.add_argument('--mixed',type=Path,required=True)
    p.add_argument('--discussion-commit',required=True);p.add_argument('--combined-commit',required=True)
    p.add_argument('--lexbor',type=Path,required=True);p.add_argument('--out',type=Path,required=True)
    p.add_argument('--acknowledge-converged',action='store_true')
    a=p.parse_args()
    if not a.acknowledge_converged:p.error('explicit frozen convergence admission required')
    if git(['status','--porcelain']):p.error('evaluation tooling checkout must be clean')
    # Exact commit IDs, not worktree states or moving branch names.
    if not all(len(x)==40 and x==pin(x) for x in (a.discussion_commit,a.combined_commit)):
        p.error('frozen discussion and combined commits must be exact full IDs')
    real=a.real.resolve(strict=True);mixed=a.mixed.resolve(strict=True);lexbor=a.lexbor.resolve(strict=True)
    out=a.out.resolve();os.umask(0o077)
    if out.is_relative_to(REPO):p.error('campaign output outside checkout required')
    out.mkdir(mode=0o700,parents=False,exist_ok=False)
    ver=[verify(real,EXPECTED_ARTICLE_RESERVE),verify_mixed(mixed,EXPECTED_MIXED_RESERVE)]
    (out/'input-verification.json').write_text(json.dumps(ver,indent=2))
    commits=dict(zip(LABELS,(pin(BASE),pin(ARTICLE),a.discussion_commit,a.combined_commit)))
    bins={label:build(label,commit,label in ('discussion-only','combined'),out,lexbor) for label,commit in commits.items()}
    frozen={'commits':commits,'input_seals':[EXPECTED_ARTICLE_RESERVE,EXPECTED_MIXED_RESERVE],
            'lexbor_sha256':sha(lexbor),'binaries':{k:sha(v) for k,v in bins.items()},
            'probe_sha256':sha(HERE/'followup_quality_probe.d'),'evaluator_sha256':sha(Path(__file__)),
            'evaluation_commit':pin('HEAD')}
    (out/'freeze.json').write_text(json.dumps(frozen,indent=2))
    # Reverify source bytes after the builds and immediately before exclusive
    # admission. Each batch is checked again before each actual probe.
    ver_after=[verify(real,EXPECTED_ARTICLE_RESERVE),verify_mixed(mixed,EXPECTED_MIXED_RESERVE)]
    if ver!=ver_after:raise ValueError('post-build source verification mismatch')
    (out/'post-build-input-verification.json').write_text(json.dumps(ver_after,indent=2))
    # Hash the exact bytes we parse into memory; never trust an unchecked
    # post-verification reread, even within the controlled private cache.
    campaigns=[('articles',real,False,read_sealed_manifest(real,EXPECTED_ARTICLE_RESERVE)),
               ('mixed',mixed,True,read_sealed_manifest(mixed,EXPECTED_MIXED_RESERVE))]
    for _,manifest,is_mixed,cases in campaigns:
        for case in cases:verify_case_bytes(case,manifest.parent,is_mixed)
    admit_final(frozen)
    for name,manifest,is_mixed,cases in campaigns:
        with (out/(name+'.jsonl')).open('x') as f:
            for row in evaluate_once(cases,manifest.parent,bins,is_mixed):f.write(json.dumps(row)+'\n')
    (out/'SUCCESS.json').write_text(json.dumps({'frozen':frozen,'reports':{p.name:sha(p) for p in out.glob('*.jsonl')}},indent=2))
    print(json.dumps({'status':'complete','frozen':frozen['commits'],'report_count':2}))


if __name__=='__main__':
    try:main()
    except (OSError,ValueError,RuntimeError,subprocess.SubprocessError):
        raise SystemExit('private frozen campaign failed; inspect private build/status evidence; no record-level diagnostics emitted') from None
