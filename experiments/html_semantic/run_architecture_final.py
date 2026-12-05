#!/usr/bin/env python3
"""One-shot ownership campaign. Final admission requires exact reviewed plan."""
from __future__ import annotations
import argparse, collections, hashlib, json, os, subprocess, tarfile, types
from pathlib import Path
from run_parallel_final import canonical, verified_cohorts, summarize_cohorts, admit, structures, sum_metrics
from run_followup_final import article_metrics, aggregate_article, paired_article, article_primary, buckets, git, pin, sha, verify_case_bytes
from evaluate_complete_threads import metrics as thread_metrics, aggregate as thread_aggregate, paired_ci as thread_ci
from evaluate_parallel_metadata import field_counts
from evaluate_ownership_evidence import metrics as evidence_metrics
from evaluate_structural_alignment import metrics as structure_metrics

HERE=Path(__file__).resolve().parent
REPO=HERE.parents[1]
BASE='9781f210c10af8adc7ce6fde159676425d81dae3'
PRIOR='c8be4df03e4064805eea87a62df5916d1b2da1fd'
FROZEN={
 'editorial-final':('editorial','3982635f1ab0bbb759fbed1ccf44f64748fcee0939732d1ee9ca717a65f2c477'),
 'editorial-final-supplement':('editorial','e25a6b15b3d5df16f54caaf01ab294171f9cd5b5017a72387bd13ea601a80acb'),
 'forum-final':('mixed','2b226bb7ac8677c56e2b10bcadf62947d46dcf8add6d6564f26d760eb65e8be9')}
BLIND={
 'editorial-validation':('editorial','7dbf8fc28572f7c1546b9173aa37bcefaa6bd38512959b774339945a0919e3f1'),
 'editorial-validation-supplement':('editorial','c23c13b0a4ac78590c9af4afb7f9988d98ca0088bbdb41a9958bd274bd1eba9e'),
 'editorial-validation-localnews':('editorial','f93cfdc719e9f74779d011004e11cfafa2f88ff491ae8fac07cba3476ce354d3'),
 'forum-validation':('mixed','67a60ac7a9a3fd5259c20d5510a71bef2c5f83d339601fee60c8f1b0d3d8bac5')}
PROJECTION_EVALUATOR='762c6f92cb2ffe30fe0f8e86cf56943c9d381d60'
FLAGS={'annotate-source-metadata','owned-editorial','include-alternates','include-region-evidence','include-discussion-graph'}
LANES={'metadata-only':'annotate-source-metadata','regions-only':'owned-editorial','alternates-only':'include-alternates','projection-only':'include-region-evidence','discussion-only':'include-discussion-graph'}


def validate_plan(plan):
    candidate=plan['candidate_commit']
    if len(candidate)!=40 or pin(candidate)!=candidate:raise ValueError('exact candidate required')
    git(['merge-base','--is-ancestor',PRIOR,candidate])
    enabled=plan['enabled_flags']
    if not isinstance(enabled,list) or len(enabled)!=len(set(enabled)) or not set(enabled)<=FLAGS:raise ValueError('invalid activation set')
    modes={'legacy':dict(commit=BASE,route='legacy',options={}),
           'prior':dict(commit=PRIOR,route='discussion',options={}),
           'analysis-only':dict(commit=candidate,route='ownership',options={}),
           'combined-default':dict(commit=candidate,route='ownership',options={})}
    for lane,flag in LANES.items():
        modes[lane]=dict(commit=candidate,route='ownership',options={flag:True} if flag in enabled else {})
    modes['combined']=dict(commit=candidate,route='ownership',options={k:True for k in enabled})
    return modes


def build(label,mode,out,lex):
    source=out/(label+'-src');source.mkdir()
    archive=out/(label+'.tar')
    with archive.open('xb') as f:subprocess.run(['git','-C',str(REPO),'archive',mode['commit']],stdout=f,check=True)
    with tarfile.open(archive) as t:t.extractall(source,filter='data')
    archive.unlink()
    binary=out/(label+'-probe')
    cmd=['ldc2','-O2','-preview=dip1000','-I'+str(source/'source'),'-i','-of='+str(binary)]
    if mode['route']!='legacy':cmd.append('-d-version=FollowupDiscussionStage')
    cmd += [str(HERE/'architecture_quality_probe.d'),str(lex)]
    with (out/(label+'.build.log')).open('xb') as f:
        subprocess.run(cmd,cwd=source,stdout=f,stderr=subprocess.STDOUT,timeout=900,check=True)
    return binary


def native(binary,mode,batch,root,mixed):
    route=mode['route']
    if route=='legacy':route='legacy-mixed' if mixed else 'article'
    cmd=[str(binary),route,canonical(mode['options']).decode(),'{}']
    for c in batch:
        verify_case_bytes(c,root,mixed)
        cmd += [str(root/c['path']),c.get('final_url') or c['url']]
    p=subprocess.run(cmd,stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=300,check=True)
    rows=[json.loads(r) for r in p.stdout.splitlines()]
    if len(rows)!=len(batch) or any(not isinstance(r.get('documents'),list) for r in rows):raise ValueError('native result mismatch')
    return rows


def projection_evaluator():
    # Reuse the reviewed lane evaluator, pinned independently of runtime.
    name='experiments/html_semantic/evaluate_ownership_projection.py'
    raw=subprocess.check_output(['git','-C',str(REPO),'show',PROJECTION_EVALUATOR+':'+name])
    module=types.ModuleType('frozen_projection_evaluator')
    module.__file__=str(REPO/name)
    exec(compile(raw,module.__file__,'exec'),module.__dict__)
    return module.evidence_metrics


def evaluate(cohorts,modes,binaries):
    projection=projection_evaluator()
    data=collections.defaultdict(lambda:collections.defaultdict(lambda:collections.defaultdict(list)))
    families=sorted({c.get('publisher_family') or c['registrable_domain'] for v in cohorts.values() for c in v['cases']})
    codes={f:'family:'+str(i+1).zfill(2) for i,f in enumerate(families)}
    def put(channel,label,name,c,root,value):
        family=c.get('publisher_family') or c['registrable_domain']
        for group in set(buckets(c,root))|{'cohort:'+name,codes[family]}:
            data[channel][label][group].append((family,value))
    for name,v in sorted(cohorts.items()):
        root=v['root'];mixed=v['kind']=='mixed';cases=v['cases']
        for label,mode in modes.items():
            for start in range(0,len(cases),16):
                batch=cases[start:start+16]
                for c,row in zip(batch,native(binaries[label],mode,batch,root,mixed)):
                    put('ownership-evidence',label,name,c,root,evidence_metrics(c,row,root))
                    if mixed:
                        put('discussion',label,name,c,root,thread_metrics(c,row,'markdown'))
                        target=next((d for d in c['documents'] if d['type']=='article'),None)
                    else:target=c
                    if target:
                        put('editorial',label,name,c,root,article_metrics(c,row,root,target))
                        doc,_=article_primary(row)
                        fields=field_counts(c,doc.get('metadata',{}));fields['pages']=1
                        put('metadata',label,name,c,root,fields)
                        s=structures(c)
                        if s:
                            st=structure_metrics(s,doc.get('text',''));st['pages']=1
                            put('structure',label,name,c,root,st)
                        # Complete independent table grid annotation required.
                        # Source evidence is scored independently of GFM text.
                        if target.get('structure') is not None:
                            put('projection-evidence',label,name,c,root,
                                projection(target['structure'],doc.get('ownership-region:v1')))
    for channel,labels in sorted(data.items()):
        aggregate=aggregate_article if channel=='editorial' else thread_aggregate if channel=='discussion' else sum_metrics
        for label,groups in labels.items():
            for group,rs in sorted(groups.items()):
                yield dict(channel=channel,mode=label,group=group,domains=len({f for f,_ in rs}),**aggregate(rs))
                if label!='prior' and channel in ('editorial','discussion'):
                    pair=paired_article if channel=='editorial' else thread_ci
                    result=pair(labels['prior'][group],rs)
                    if result is not None:yield dict(channel=channel,group=group,pair=['prior',label],**result)


def validation_cohorts(config):
    items=json.loads(config.read_bytes());result={};families={};seen=set()
    if len(items)!=len(BLIND):raise ValueError('validation cohort mismatch')
    for v in items:
        name=v['name'];kind,digest=BLIND[name]
        if name in result or v['kind']!=kind or v['manifest_sha256']!=digest:raise ValueError('invalid validation seal')
        path=Path(v['manifest']).resolve(strict=True)
        if sha(path)!=digest:raise ValueError('validation seal mismatch')
        cases=json.loads(path.read_bytes())
        for case in cases:
            if case['partition']!='validation':raise ValueError('wrong validation partition')
            verify_case_bytes(case,path.parent,kind=='mixed')
            f=case['publisher_family']
            if case['sha256'] in seen or (f in families and families[f]!=name):raise ValueError('cross-cohort case or family')
            seen.add(case['sha256']);families[f]=name
        result[name]=dict(root=path.parent,kind=kind,digest=digest,cases=cases)
    return result


def verify_smoke_outputs(mode,article,thread,expected_payload,expected_article):
    """Require positive native payloads before admitting final input."""
    doc,_=article_primary(article)
    if (not doc or article.get('status')!='emitted' or not doc.get('text') or
            expected_article not in doc['text'] or
            doc.get('metadata',{}).get('title')!='Wooden toy library'):
        raise ValueError('authored editorial did not produce expected content/metadata')
    if mode['route']!='legacy':
        if doc['type'] not in ('article','other') or (doc['type']=='other' and doc.get('selection')!='compatibility-fallback'):
            raise ValueError('authored editorial was not an article or explicit fallback')
        discussion=[d for d in thread.get('documents',[]) if d['type'] in ('discussion','forum')]
        if thread.get('status')!='emitted' or len(discussion)!=1 or not discussion[0].get('replies'):
            raise ValueError('authored forum did not produce discussion reply')
    opts=mode['options']
    sections={'include-region-evidence':'ownership-region:v1',
              'include-alternates':'alternate-representations:v1',
              'include-discussion-graph':'discussion-graph:v1'}
    for flag,section in sections.items():
        observed=[d[section] for r in (article,thread) for d in r['documents'] if section in d]
        if not opts.get(flag):
            if observed:raise ValueError('disabled authored section emitted')
            continue
        if not observed:raise ValueError('enabled authored section absent')
        if flag=='include-region-evidence':
            evidence=doc.get(section,{})
            tables=evidence.get('tables',[])
            if not tables or not any(a.get('text')=='Cube' for t in tables for a in t.get('anchors',[])):
                raise ValueError('authored source table evidence missing')
        elif flag=='include-alternates':
            alternatives=doc.get(section,{}).get('representations',[])
            if not any(a.get('kind')=='republishControl' and a.get('payload')==expected_payload for a in alternatives):
                raise ValueError('authored alternate payload missing')
        else:
            if not any(v.get('modified',{}).get('value')=='2026-01-01T12:00:00Z' and
                       v.get('posted',{}).get('value')=='2026-01-01T10:00:00Z' and
                       v.get('author',{}).get('value')=='Writer'
                       for s in observed for v in s.get('vertices',[])):
                raise ValueError('authored graph metadata missing')


def authored_smoke(modes,binaries,out):
    root=out/'authored';root.mkdir()
    para='The public reading room announced a new display of painted wooden toys, arranged by size and shape for visitors and families. Volunteers explained the display schedule and invited residents to the next public meeting.'
    next_para='The brightly colored examples will be available for visitors during the summer programme, and a second paragraph describes the novel toy arrangements in more detail.'
    correction='Independent correction preserved.'
    payload=f'<p>{para}</p><p>{correction}</p>'
    from html import escape
    raw=(f'<html><head><title>Wooden toy library</title><meta property="og:title" content="Wooden toy library"></head>'
         f'<body><article itemscope itemtype="https://schema.org/NewsArticle"><h1 itemprop="headline">Wooden toy library</h1>'
         f'<p>{para}</p><table><tr><th>Shape</th><th>Count</th></tr><tr><td>Cube</td><td>Two</td></tr></table>'
         f'<p>{next_para}</p></article><div class="republish-popup"><textarea>{escape(payload)}</textarea></div></body></html>').encode()
    (root/'authored.html').write_bytes(raw)
    text=para+' Shape Count Cube Two '+next_para
    (root/'authored.txt').write_text(text)
    c=dict(path='authored.html',sha256=hashlib.sha256(raw).hexdigest(),gold='authored.txt',reference_sha256=hashlib.sha256(text.encode()).hexdigest(),url='https://authored.invalid/a',publisher_family='authored.invalid',registrable_domain='authored.invalid',language='en',page_type='article',
        alternate_representations=[dict(kind='republish-control',source_payload=payload,source_text=para+'\n\n'+correction,residual_paragraphs=[correction])],
        ownership_regions=[dict(role='editorial',block_texts=[para,next_para])],
        structure={'tables':[{'rows':[[{'row':0,'column':0,'text':'Shape','header':True},{'row':0,'column':1,'text':'Count','header':True}],
                                     [{'row':1,'column':0,'text':'Cube','header':False},{'row':1,'column':1,'text':'Two','header':False}]]}]})
    body='I arranged the wooden toys on a shelf.'
    thread=('<html><body><main itemscope itemtype="https://schema.org/DiscussionForumPosting">'
           '<div itemscope itemtype="https://schema.org/Comment" id="post-1">'
           '<span itemprop="author">Writer</span><time itemprop="datePublished" datetime="2026-01-01T10:00:00Z">Morning</time>'
           '<meta itemprop="dateModified" content="2026-01-01T12:00:00Z">'
           '<p itemprop="text">'+body+'</p></div></main></body></html>').encode()
    (root/'thread.html').write_bytes(thread);(root/'thread.txt').write_text(body)
    forum=dict(path='thread.html',sha256=hashlib.sha256(thread).hexdigest(),url='https://forum.invalid/a',
        publisher_family='forum.invalid',registrable_domain='forum.invalid',language='en',page_type='forum',
        discussion_scope='complete-visible-capture',explicit_discussion_absent=False,
        documents=[dict(type='discussion',gold='thread.txt',reference_sha256=hashlib.sha256(body.encode()).hexdigest(),
            required=[body],forbidden=[],replies=[dict(id='post-1',body=body,text=body,parent_known=True,parent_id=None,
                author_known=True,author='Writer',timestamp_known=True,timestamp='2026-01-01T10:00:00Z',
                modified_timestamp='2026-01-01T12:00:00Z')])])
    for label,mode in modes.items():
        article=native(binaries[label],mode,[c],root,False)[0]
        observed_thread=native(binaries[label],mode,[forum],root,True)[0]
        verify_smoke_outputs(mode,article,observed_thread,payload,para)
    result=list(evaluate({'smoke':dict(kind='editorial',root=root,cases=[c]), 'thread':dict(kind='mixed',root=root,cases=[forum])},modes,binaries))
    if not {'editorial','discussion','metadata','structure','ownership-evidence','projection-evidence'} <= {r['channel'] for r in result}:
        raise ValueError('authored smoke incomplete')
    return len(result)


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--cohorts',type=Path,required=True);p.add_argument('--plan',type=Path,required=True)
    p.add_argument('--plan-sha',required=True);p.add_argument('--lexbor',type=Path,required=True)
    p.add_argument('--out',type=Path,required=True);p.add_argument('--partition',choices=['validation','final'],required=True)
    p.add_argument('--acknowledge-converged',action='store_true')
    a=p.parse_args();os.umask(0o077)
    plan_bytes=a.plan.read_bytes()
    if hashlib.sha256(plan_bytes).hexdigest()!=a.plan_sha or git(['status','--porcelain']):raise ValueError('sealed clean evaluator required')
    evaluator_commit=pin('HEAD')
    if a.partition=='final' and not a.acknowledge_converged:raise ValueError('final explicit freeze required')
    modes=validate_plan(json.loads(plan_bytes))
    cohorts=verified_cohorts(a.cohorts,FROZEN) if a.partition=='final' else validation_cohorts(a.cohorts)
    summary=summarize_cohorts(cohorts)
    out=a.out.resolve();lex=a.lexbor.resolve(strict=True)
    if out.is_relative_to(REPO):raise ValueError('private output required')
    out.mkdir(mode=0o700,parents=False,exist_ok=False)
    by_commit={};binaries={}
    for label,m in modes.items():
        if m['commit'] not in by_commit:by_commit[m['commit']]=build(label,m,out,lex)
        binaries[label]=by_commit[m['commit']]
    smoke=authored_smoke(modes,binaries,out)
    current=verified_cohorts(a.cohorts,FROZEN) if a.partition=='final' else validation_cohorts(a.cohorts)
    if summary!=summarize_cohorts(current):raise ValueError('cohorts changed after build')
    if pin('HEAD')!=evaluator_commit or git(['status','--porcelain']):raise ValueError('evaluator changed after build')
    frozen=dict(input_seals=sorted(v['digest'] for v in current.values()),cohorts=summary,plan_sha=a.plan_sha,modes=modes,
        lexbor_sha=sha(lex),binaries={k:sha(v) for k,v in binaries.items()},evaluation_commit=evaluator_commit,projection_evaluator_commit=PROJECTION_EVALUATOR,smoke_rows=smoke)
    (out/'freeze.json').write_text(json.dumps(frozen,indent=2))
    if a.partition=='final':admit(frozen,Path.home()/'Library/Caches/scrubd-arch-private/final-run-admissions')
    with (out/'aggregate.jsonl').open('x') as f:
        for row in evaluate(current,modes,binaries):f.write(json.dumps(row,sort_keys=True)+'\n')
    digest=sha(out/'aggregate.jsonl')
    (out/'SUCCESS.json').write_text(json.dumps(dict(frozen=frozen,aggregate_sha=digest),indent=2))
    print(json.dumps(dict(status='complete',partition=a.partition,aggregate_sha=digest,cohorts=summary),sort_keys=True))


if __name__=='__main__':
    try:main()
    except (ValueError,RuntimeError,OSError,subprocess.SubprocessError,KeyError,TypeError):
        raise SystemExit('private ownership campaign failed; no source diagnostics emitted') from None
