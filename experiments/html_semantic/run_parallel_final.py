#!/usr/bin/env python3
"""Coordinator-only one-shot sealed parallel quality campaign.

All inputs, candidate refs and options are frozen before any extraction. The
canonical admission key is the full ordered set of independently fixed source/
reference manifest seals, and not a caller-selected path. Never print source
paths, identities, text, or private subprocess diagnostics.
"""
from __future__ import annotations
import argparse,collections,hashlib,importlib.util,json,os,re,subprocess,sys,tarfile,random
from pathlib import Path
from run_followup_final import (article_metrics,aggregate_article,paired_article,
    buckets,article_primary,read_sealed_manifest,verify_case_bytes,git,pin,sha)
from evaluate_complete_threads import metrics as thread_metrics,aggregate as thread_aggregate,paired_ci as thread_ci
from evaluate_parallel_metadata import field_counts

HERE=Path(__file__).resolve().parent;REPO=HERE.parents[1]
BASE='9781f210c10af8adc7ce6fde159676425d81dae3'
PRIOR='40a4fa33b920300efce8989cda190a469bea79b6'
EXPECTED={
    'forums-final':('mixed','a512e48dd8106332a4a3362b2090b297a5c1467b6c2f3e266df6896c27ba92ea'),
    'structure-final':('editorial','15f9231201d48bcc83f92df96d572dc63491d4e99939b08089f91e9ba40020df'),
    'structure-final-supplement':('editorial','9fc407c532fe0318d41d3d8c48787a44ae6479ff0b2c984d3c87c95e5b4a3afb'),
    'multilingual-final':('editorial','a3c30924d8eeccd50b27fa3f077ed71b60b23a3f80ff8a7bc47bc3a416b4633d'),
}
REQUIRED_MODES={'legacy','prior','article-only','discussion-only','metadata-only','structure-only','combined','combined-default'}
MODE_NAME=re.compile(r'^[a-z][a-z0-9-]{0,39}$')
FORBIDDEN_OPTION={'charset','max-html-bytes'} # exact input and bounds shared.

def canonical(value):
    return json.dumps(value,sort_keys=True,separators=(',',':')).encode()

def verified_cohorts(cohort_json,expected=EXPECTED):
    """Hash exact manifest bytes parsed into memory and every sealed input."""
    items=json.loads(cohort_json.read_bytes())
    if not isinstance(items,list) or len(items)!=len(expected):raise ValueError('sealed cohort set mismatch')
    result={};families={};html_seen=set()
    for v in items:
        name=v['name']
        if name in result or name not in expected:raise ValueError('unknown or repeated sealed cohort')
        kind,digest=expected[name]
        if v.get('kind')!=kind or v.get('manifest_sha256')!=digest:raise ValueError('unexpected seal')
        manifest=Path(v['manifest']).resolve(strict=True);root=manifest.parent
        cases=read_sealed_manifest(manifest,digest)
        if not cases or any(r.get('partition')!='final' or r.get('split')!='heldout' for r in cases):raise ValueError('wrong final partition')
        for case in cases:
            if kind=='mixed' and case.get('discussion_scope')!='complete-visible-capture':raise ValueError('incomplete mixed gold')
            family=case.get('publisher_family') or case['registrable_domain']
            # A source identity cannot enter two separately labelled reserves.
            if case['sha256'] in html_seen:raise ValueError('duplicate sealed HTML')
            html_seen.add(case['sha256'])
            if family in families and families[family]!=name:raise ValueError('cross-reserve family')
            families[family]=name
            verify_case_bytes(case,root,kind=='mixed')
        result[name]=dict(kind=kind,digest=digest,root=root,cases=cases)
    if set(result)!=set(expected):raise ValueError('missing sealed cohort')
    return result

def summarize_cohorts(cohorts):
    return {name:{'seal':x['digest'],'kind':x['kind'],'pages':len(x['cases']),
        'domains':len({r['registrable_domain'] for r in x['cases']}),
        'families':len({r.get('publisher_family') or r['registrable_domain'] for r in x['cases']}),
        'languages':dict(collections.Counter(r.get('language','unknown') for r in x['cases']))}
        for name,x in sorted(cohorts.items())}

def validate_plan(plan):
    modes=plan['modes']
    if not isinstance(modes,dict) or set(modes)!=REQUIRED_MODES:raise ValueError('exact ablation mode set required')
    for label,v in modes.items():
        if not MODE_NAME.fullmatch(label):raise ValueError('bad mode name')
        commit=v['commit']
        if not isinstance(commit,str) or len(commit)!=40 or pin(commit)!=commit:raise ValueError('commit must be exact')
        if not isinstance(v.get('split'),bool):raise ValueError('split route must be explicit')
        for key in ('editorial_options','metadata_options','discussion_options'):
            opts=v.get(key,{})
            if not isinstance(opts,dict) or opts.keys()&FORBIDDEN_OPTION:raise ValueError('extraction bounds or option shape changed')
        if not v['split'] and v.get('discussion_options'):raise ValueError('legacy discussion options unsupported')
    if modes['legacy']['commit']!=BASE or modes['legacy']['split']:raise ValueError('legacy reference changed')
    if modes['prior']['commit']!=PRIOR or not modes['prior']['split']:raise ValueError('prior reference changed')
    if any(modes['legacy'].get(k) or modes['prior'].get(k) for k in ('editorial_options','metadata_options','discussion_options')):raise ValueError('baseline options changed')
    if any(not modes[label]['split'] for label in modes if label!='legacy'):raise ValueError('prior-derived mode must preserve split route')
    if modes['combined-default']['commit']!=modes['combined']['commit'] or modes['combined-default']['split']!=modes['combined']['split'] or any(modes['combined-default'].get(k) for k in ('editorial_options','metadata_options','discussion_options')):raise ValueError('combined default ablation invalid')
    allowed={'article-only':set(),'discussion-only':{'discussion_options'},'metadata-only':{'metadata_options'},'structure-only':{'editorial_options'}}
    for label,permitted in allowed.items():
        if any(modes[label].get(k) for k in {'editorial_options','metadata_options','discussion_options'}-permitted):raise ValueError('lane options cross semantic boundary')
    for key,owner in [('editorial_options','structure-only'),('metadata_options','metadata-only')]:
        if modes['combined'].get(key,{})!=modes[owner].get(key,{}):raise ValueError('combined options differ from isolated lane')
    # Integration explicitly forwards the reviewed renderer options to the
    # combined ordered region renderer. Standalone structural + discussion
    # ablations remain separate and cannot silently opt into each other.
    forwarded={'gfm-headerless-tables','gfm-table-spans','preserve-join-controls'}
    split_opts=dict(modes['discussion-only'].get('discussion_options',{}))
    for key,value in modes['combined'].get('editorial_options',{}).items():
        if key in forwarded:
            if key in split_opts and split_opts[key]!=value:raise ValueError('conflicting forwarded renderer option')
            split_opts[key]=value
    if modes['combined'].get('discussion_options',{})!=split_opts:raise ValueError('combined split options differ from seam contract')
    for label,m in modes.items():
        if label!='legacy':
            git(['merge-base','--is-ancestor',PRIOR,m['commit']])
    evaluator=plan['structure_evaluator_commit']
    if len(evaluator)!=40 or pin(evaluator)!=evaluator:raise ValueError('unfrozen evaluator')
    return modes

def build(label,m,out,lexbor):
    source=out/(label+'-source');source.mkdir()
    archive=out/(label+'.tar')
    with archive.open('xb') as f:subprocess.run(['git','-C',str(REPO),'archive',m['commit']],stdout=f,check=True)
    with tarfile.open(archive) as tf:tf.extractall(source,filter='data')
    archive.unlink();binary=out/(label+'-probe')
    args=['ldc2','-O2','-preview=dip1000','-I'+str(source/'source'),'-i','-of='+str(binary)]
    if m['split']:args.append('-d-version=FollowupDiscussionStage')
    args.extend([str(HERE/'parallel_quality_probe.d'),str(lexbor)])
    with (out/(label+'.build.log')).open('xb') as log:
        subprocess.run(args,cwd=source,stdout=log,stderr=subprocess.STDOUT,timeout=900,check=True)
    return binary

def run_native(binary,m,route,batch,root):
    meta=m.get('metadata_options',{})
    opts=m.get('editorial_options',{}) if route in ('article','legacy-mixed') else m.get('discussion_options',{}) if route=='discussion' else {}
    for c in batch:verify_case_bytes(c,root,'documents' in c)
    args=[str(binary),route,canonical(opts).decode(),canonical(meta).decode()]
    for c in batch:args.extend([str(root/c['path']),c.get('final_url') or c['url']])
    try:
        x=subprocess.run(args,capture_output=True,check=True,timeout=300)
        lines=x.stdout.splitlines()
        if len(lines)!=len(batch):raise ValueError('wrong native row count')
        rows=[json.loads(l) for l in lines]
        if any(not isinstance(r,dict) or not isinstance(r.get('documents'),list) for r in rows):raise ValueError('wrong native row shape')
        return rows
    except (subprocess.SubprocessError,ValueError,OSError):
        raise RuntimeError('private native evaluation failed; diagnostics withheld') from None

def structures(c):
    if c.get('structure') is not None:return [c['structure']]
    if c.get('structure_gold') is not None:
        out=collections.defaultdict(list)
        keys={'paragraph':'paragraphs','list_item':'list_items','quote':'quotes','caption':'captions'}
        for n in c['structure_gold']:
            role=n['role']
            if role=='image' and n.get('src'):out['images'].append({'src':n['src']})
            elif role=='heading' and n.get('text'):
                m=re.fullmatch(r'h([1-6])(?:\[\d+\])?',n['xpath'].rsplit('/',1)[-1])
                if m:out['headings'].append({'level':int(m.group(1)),'text':n['text']})
            elif role in keys and n.get('text'):out[keys[role]].append({'text':n['text']})
        return [dict(out)] if out else []
    return [d['structure'] for d in c.get('documents',[]) if d['type']=='article' and d.get('structure') is not None]

def sum_metrics(rs):
    out=collections.Counter()
    for _,item in rs:out.update(item)
    return dict(out)

def metadata_delta(base,candidate,numerator,denominator,draws=2000):
    if len(base)!=len(candidate):raise ValueError('metadata cohort changed')
    domains=collections.defaultdict(lambda:[0,0,0])
    for (d,b),(other,c) in zip(base,candidate):
        if d!=other or b.get(denominator,0)!=c.get(denominator,0):raise ValueError('metadata gold changed')
        if not b.get(denominator,0):continue
        x=domains[d];x[0]+=b.get(numerator,0);x[1]+=c.get(numerator,0);x[2]+=b[denominator]
    if not domains:return None
    groups=list(domains.values());rng=random.Random(20261205);ds=[]
    for _ in range(draws):
        sample=rng.choices(groups,k=len(groups))
        ds.append(sum(c-b for b,c,_ in sample)/sum(n for _,_,n in sample))
    ds.sort()
    return {'field':numerator,'paired_exact_rate_delta':sum(c-b for b,c,_ in groups)/sum(n for _,_,n in groups),
            'ci95':[ds[int(.025*draws)],ds[int(.975*draws)-1]],'cluster_domains':len(groups),'draws':draws}

def evaluate(cohorts,modes,binaries,structural):
    # Each channel has its own denominator. No per-record output is retained.
    data=collections.defaultdict(lambda:collections.defaultdict(lambda:collections.defaultdict(list)))
    families=sorted({c.get('publisher_family') or c['registrable_domain'] for v in cohorts.values() for c in v['cases']})
    family_codes={f:'family:'+str(i+1).zfill(2) for i,f in enumerate(families)}
    def put(channel,label,cohort,c,root,value):
        family=c.get('publisher_family') or c['registrable_domain']
        group=set(buckets(c,root))|{'cohort:'+cohort, family_codes[family]}
        for g in group:data[channel][label][g].append((family,value))
    for name,v in sorted(cohorts.items()):
        root=Path(v['root']);cases=v['cases'];mixed=v['kind']=='mixed'
        for label,m in modes.items():
            for start in range(0,len(cases),16):
                batch=cases[start:start+16]
                if mixed:
                    route='discussion' if m['split'] else 'legacy-mixed'
                    outputs=run_native(binaries[label],m,route,batch,root)
                    for c,row in zip(batch,outputs):
                        put('discussion',label,name,c,root,thread_metrics(c,row,'markdown'))
                        t=next((d for d in c['documents'] if d['type']=='article'),None)
                        if t:
                            put('mixed-editorial',label,name,c,root,article_metrics(c,row,root,t))
                            s=structures(c)
                            if s:
                                doc,_=article_primary(row);st=structural.metrics(s,doc.get('text',''));st['pages']=1
                                put('structure',label,name,c,root,st)
                    continue
                outputs=run_native(binaries[label],m,'article',batch,root)
                # Metadata-only execution distinguishes source metadata from
                # extraction abstention or child replacement.
                meta=run_native(binaries[label],m,'metadata',batch,root)
                split_outputs=run_native(binaries[label],m,'discussion',batch,root) if m['split'] else outputs
                for c,row,row_meta,row_split in zip(batch,outputs,meta,split_outputs):
                    put('editorial',label,name,c,root,article_metrics(c,row,root,c))
                    put('editorial-optin-route',label,name,c,root,article_metrics(c,row_split,root,c))
                    document,_=article_primary(row_meta)
                    fields=field_counts(c,document.get('metadata',{}));fields['pages']=1
                    put('metadata-only-stage',label,name,c,root,fields)
                    s=structures(c)
                    if s:
                        doc,_=article_primary(row)
                        st=structural.metrics(s,doc.get('text',''));st['pages']=1
                        put('structure',label,name,c,root,st)
    for channel,modes_data in sorted(data.items()):
        agg=aggregate_article if channel.startswith('editorial') or channel=='mixed-editorial' else thread_aggregate if channel=='discussion' else sum_metrics
        for label,groups in modes_data.items():
            for group,rs in sorted(groups.items()):
                totals=agg(rs)
                if channel=='structure':
                    n=totals.get('cell_reference',0)+totals.get('cell_output',0)
                    totals['cell_anchor_f1']=2*totals.get('cell_anchor_exact',0)/n if n else None
                yield dict(channel=channel,mode=label,group=group,domains=len({k for k,_ in rs}),**totals)
        # Independent family-cluster paired intervals; no label-based output
        # matching or aggregate count overlap is used to match source records.
        if channel.startswith('editorial') or channel=='mixed-editorial' or channel=='discussion':
            pair=paired_article if channel!='discussion' else thread_ci
            baseline=modes_data['prior']
            for label,groups in modes_data.items():
                if label=='prior':continue
                for group,rs in sorted(groups.items()):
                    result=pair(baseline[group],rs)
                    if result is not None:yield dict(channel=channel,group=group,pair=['prior',label],**result)
        elif channel=='metadata-only-stage':
            for label,groups in modes_data.items():
                if label=='prior':continue
                for group,rs in sorted(groups.items()):
                    base=modes_data['prior'][group]
                    names=set(k for _,v in base for k in v.keys())
                    for n in sorted(names):
                        if n.endswith(':literal_exact'):d=n.removesuffix(':literal_exact')+':known'
                        elif n.endswith(':day_exact'):d=n.removesuffix(':day_exact')+':day_comparable'
                        elif n.endswith(':normalized_exact'):d=n.removesuffix(':normalized_exact')+':known'
                        else:continue
                        result=metadata_delta(base,rs,n,d)
                        if result is not None:yield dict(channel=channel,group=group,pair=['prior',label],**result)
        elif channel=='structure':
            # Native evaluator's aligned cell-anchor counts supply the paired
            # family resample, preserving all source rows in each family.
            for label,groups in modes_data.items():
                if label=='prior':continue
                for group,rs in sorted(groups.items()):
                    base=modes_data['prior'][group]
                    if len(base)!=len(rs):raise ValueError('structure sample changed')
                    d=collections.defaultdict(lambda:dict(prior=collections.Counter(),candidate=collections.Counter()))
                    for (f,b),(g,c) in zip(base,rs):
                        if f!=g:raise ValueError('structure source group changed')
                        d[f]['prior'].update(b);d[f]['candidate'].update(c)
                    yield dict(channel=channel,group=group,pair=['prior',label],
                        paired_structural_rate_delta_pp_ci95=structural.paired_intervals(d,'prior','candidate'),domains=len(d))

def authored_smoke(modes,binaries,structural,out):
    # This redistributable authored fixture is unrelated to any final input.
    # Exercise every exact route/option and every aggregate/paired API before
    # exclusive final admission, including structure metrics and metadata.
    root=out/'authored-smoke';root.mkdir()
    pages=[(
        'editorial',b'<html lang="en"><head><title>Independent toy catalogue</title><meta property="og:title" content="Independent toy catalogue"><meta property="article:published_time" content="2026-01-20T10:00:00Z"><link rel="canonical" href="/a"></head><body><article><h1>Independent toy catalogue</h1><p>A reader arranged painted wooden blocks by shape and size in a small cabinet. The brightly colored pieces form an independently authored test of the visible editorial stage.</p><table><thead><tr><th>Shape</th><th>Count</th></tr></thead><tbody><tr><td>Cube</td><td>Two</td></tr></tbody></table><p>A second paragraph restores sequence evidence after the table and allows a visible comparison with the original authored document.</p></article></body></html>',
        '''A reader arranged painted wooden blocks by shape and size in a small cabinet. The brightly colored pieces form an independently authored test of the visible editorial stage.

Shape Count Cube Two

A second paragraph restores sequence evidence after the table and allows a visible comparison with the original authored document.'''
      ),(
        'mixed',b'<html><head><title>Independent authored thread</title></head><body><main itemscope itemtype="https://schema.org/DiscussionForumPosting"><div itemscope itemtype="https://schema.org/Comment" id="post-1"><span itemprop="author">Writer</span><time itemprop="datePublished" datetime="2026-01-20T10:00:00Z">Morning</time><p itemprop="text">I made a small wooden toy.</p></div><div itemscope itemtype="https://schema.org/Comment" id="post-2"><span itemprop="author">Reader</span><p itemprop="text">Thank you for sharing the toy.</p></div></main></body></html>',
        '''I made a small wooden toy.

Thank you for sharing the toy.'''
      )]
    cohorts={}
    for kind,raw,gold in pages:
        name='authored-'+kind;fname=name+'.html';gname=name+'.txt'
        (root/fname).write_bytes(raw);(root/gname).write_text(gold)
        c=dict(partition='final',split='heldout',language='en',page_type='article' if kind=='editorial' else 'forum',
               registrable_domain=name+'.invalid',publisher_family=name+'.invalid',path=fname,sha256=hashlib.sha256(raw).hexdigest(),
               url='https://'+name+'.invalid/a')
        d=dict(type='article' if kind=='editorial' else 'discussion',gold=gname,reference_sha256=hashlib.sha256(gold.encode()).hexdigest())
        if kind=='editorial':
            c.update(gold=gname,reference_sha256=d['reference_sha256'],metadata={'title':'Independent toy catalogue','publish_date':'2026-01-20','canonical_url':c['url']},
                     structure={'tables':[{'rows':[[{'row':0,'column':0,'text':'Shape','header':True},{'row':0,'column':1,'text':'Count','header':True}],
                                                 [{'row':1,'column':0,'text':'Cube'},{'row':1,'column':1,'text':'Two'}]]}]})
        else:
            c.update(discussion_scope='complete-visible-capture',explicit_discussion_absent=False,
                documents=[{**d,'required':['I made a small wooden toy.','Thank you for sharing the toy.'],'forbidden':[],
                   'replies':[{'id':'1','text':'I made a small wooden toy.','parent_id':None,'parent_known':True,'author':'Writer','author_known':True,'timestamp':'2026-01-20T10:00:00Z','timestamp_known':True},
                              {'id':'2','text':'Thank you for sharing the toy.','parent_id':None,'parent_known':False,'author':'Reader','author_known':True,'timestamp':None,'timestamp_known':False}]}])
        cohorts[name]={'kind':kind,'root':root,'cases':[c]}
    # Additionally exercise attached article/discussion structure scoring,
    # distinct from the standalone forum fixture above.
    name='authored-attached';fname=name+'.html';article_name=name+'.article.txt';discussion_name=name+'.discussion.txt'
    article_text='A toy library opened a reading room for children and families. Volunteers arranged the shelves and prepared new reading tables for the independently authored example.'
    discussion_text='I enjoyed the reading room.'
    raw=(f'<html><head><title>Reading room</title></head><body><article><p>{article_text}</p><table><tr><th>Object</th></tr><tr><td>Book</td></tr></table></article><section id="comments"><article class="comment" id="c1"><span class="comment-author">Reader</span><p>{discussion_text}</p></article></section></body></html>').encode()
    gold=article_text+' Object Book'
    (root/fname).write_bytes(raw);(root/article_name).write_text(gold);(root/discussion_name).write_text(discussion_text)
    c=dict(partition='final',split='heldout',language='en',page_type='article',registrable_domain=name+'.invalid',publisher_family=name+'.invalid',
           path=fname,sha256=hashlib.sha256(raw).hexdigest(),url='https://'+name+'.invalid/a',discussion_scope='complete-visible-capture',explicit_discussion_absent=False,
           documents=[
             {'type':'article','gold':article_name,'reference_sha256':hashlib.sha256(gold.encode()).hexdigest(),'required':[article_text],'forbidden':[discussion_text],
              'structure':{'tables':[{'rows':[[{'row':0,'column':0,'text':'Object','header':True}],[{'row':1,'column':0,'text':'Book'}]]}]}},
             {'type':'discussion','gold':discussion_name,'reference_sha256':hashlib.sha256(discussion_text.encode()).hexdigest(),'required':[discussion_text],'forbidden':[article_text],
              'replies':[{'id':'c1','text':discussion_text,'parent_known':True,'parent_id':None,'author':'Reader','author_known':True,'timestamp_known':False,'timestamp':None}]}])
    cohorts[name]={'kind':'mixed','root':root,'cases':[c]}
    rows=list(evaluate(cohorts,modes,binaries,structural))
    channels={r['channel'] for r in rows}
    if not {'editorial','editorial-optin-route','mixed-editorial','metadata-only-stage','structure','discussion'}<=channels:
        raise ValueError('authored smoke channels incomplete')
    if not any(r.get('channel')=='structure' and 'pair' in r for r in rows):raise ValueError('structural paired smoke missing')
    return {'channels':sorted(channels),'aggregate_rows':len(rows),'modes':len(modes)}

def admit(frozen,ledger_root=None):
    # One canonical ledger for this exact parallel campaign. The seal set is
    # sorted, so relabeling or relocating its files cannot grant a second run.
    if ledger_root is None:ledger_root=Path.home()/'Library/Caches/scrubd-parallel-private/final-run-admissions'
    ledger_root.mkdir(parents=True,mode=0o700,exist_ok=True)
    seals=sorted(frozen['input_seals'])
    key=hashlib.sha256(('\n'.join(seals)).encode()).hexdigest()
    with (ledger_root/(key+'.json')).open('x') as f:json.dump(frozen,f,indent=2)

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--cohorts',type=Path,required=True)
    p.add_argument('--plan',type=Path,required=True);p.add_argument('--plan-sha',required=True)
    p.add_argument('--lexbor',type=Path,required=True);p.add_argument('--out',type=Path,required=True)
    p.add_argument('--acknowledge-converged',action='store_true')
    a=p.parse_args()
    os.umask(0o077)
    if not a.acknowledge_converged or git(['status','--porcelain']):raise ValueError('exact frozen review admission required')
    raw=a.plan.read_bytes()
    if hashlib.sha256(raw).hexdigest()!=a.plan_sha:raise ValueError('unsealed candidate plan')
    plan=json.loads(raw);modes=validate_plan(plan)
    cohorts=verified_cohorts(a.cohorts);summary=summarize_cohorts(cohorts)
    out=a.out.resolve();lex=a.lexbor.resolve(strict=True)
    if out.is_relative_to(REPO):raise ValueError('private output outside checkout required')
    out.mkdir(mode=0o700,parents=False,exist_ok=False)
    bins={label:build(label,v,out,lex) for label,v in modes.items()}
    # Hash exact independent metric implementation from the reviewed candidate.
    evaluator=out/'structural_alignment.py'
    with evaluator.open('xb') as f:
        subprocess.run(['git','-C',str(REPO),'show',plan['structure_evaluator_commit']+':experiments/html_main_content/evaluate_structural_alignment.py'],stdout=f,check=True)
    spec=importlib.util.spec_from_file_location('frozen_structural_alignment',evaluator)
    mod=importlib.util.module_from_spec(spec);spec.loader.exec_module(mod)
    if not callable(getattr(mod,'metrics',None)) or not callable(getattr(mod,'paired_intervals',None)):raise ValueError('unexpected structural evaluator interface')
    smoke=authored_smoke(modes,bins,mod,out)
    (out/'authored-smoke-result.json').write_text(json.dumps(smoke,indent=2))
    # Verify the exact post-build manifests in memory again. No candidate probe
    # has run yet, and neither compiler nor evaluator module receives cases.
    current=verified_cohorts(a.cohorts)
    if summary!=summarize_cohorts(current):raise ValueError('sealed input changed after build')
    frozen=dict(input_seals=sorted(v['digest'] for v in current.values()),cohorts=summary,plan_sha=a.plan_sha,modes=modes,
        lexbor_sha=sha(lex),binaries={k:sha(v) for k,v in bins.items()},evaluation_commit=pin('HEAD'),
        evaluator_sha=sha(Path(__file__)),probe_sha=sha(HERE/'parallel_quality_probe.d'),structural_evaluator_sha=sha(evaluator))
    (out/'freeze.json').write_text(json.dumps(frozen,indent=2))
    admit(frozen)
    report=out/'aggregate.jsonl'
    with report.open('x') as f:
        for row in evaluate(current,modes,bins,mod):f.write(json.dumps(row,sort_keys=True)+'\n')
    (out/'SUCCESS.json').write_text(json.dumps(dict(frozen=frozen,aggregate_sha=sha(report)),indent=2))
    print(json.dumps(dict(status='complete',modes=list(modes),aggregate_sha=sha(report),cohorts=summary),sort_keys=True))

if __name__=='__main__':
    try:main()
    except (ValueError,RuntimeError,OSError,subprocess.SubprocessError,KeyError,TypeError):
        raise SystemExit('private sealed campaign failed; no record-level diagnostics emitted') from None
