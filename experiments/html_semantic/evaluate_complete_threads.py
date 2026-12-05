#!/usr/bin/env python3
"""Compare independently enumerated *visible captured* discussion snapshots.

Complete means every post visible in the supplied HTML was audited, not
that deleted, dynamic, inaccessible or later pages of a live thread were
materialized. Explicit form-only negative captures are also accepted.
Partial-source manifests must use evaluate_partial_replies instead.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path
import random
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'html_main_content'))
from compare_corpus import probe, score, words
from evaluate_partial_replies import match_replies, norm


def metrics(case, result):
    if case.get('discussion_scope')!='complete-visible-capture':
        raise ValueError('complete visible-capture annotation required')
    targets=[d for d in case.get('documents',[]) if d['type']=='discussion']
    discussion=[d for d in result.get('documents',[]) if d['type'] in ('discussion','forum')]
    out=Counter(pages=1,region_expected=len(targets),region_emitted=len(discussion),
                region_matched=min(len(targets),len(discussion)),
                false_discussion_pages=bool(discussion) and not bool(targets))
    expected=[e for t in targets for e in t['replies']]
    actual=[]
    for i,t in enumerate(discussion):
        seen=set()
        for reply in t.get('replies',[]):
            rid=reply.get('id')
            parent=reply.get('parent_id')
            if rid is None or rid in seen or (parent is not None and parent not in seen):
                out['invalid_actual_topology']+=1
            seen.add(rid)
            actual.append({**reply,'id':(i,rid),'parent_id':None if parent is None else (i,parent)})
    out['expected_replies']=len(expected)
    out['emitted_replies']=len(actual)
    matched=match_replies(expected,actual)
    strong={i:v for i,v in matched.items() if v[2] or v[1]>=.5}
    out['identified_replies']=len(strong)
    out['exact_bodies']=sum(v[2] for v in strong.values())
    out['body_f1_sum']=sum(v[1] for v in matched.values())
    ids={expected[i]['id']:actual[v[0]]['id'] for i,v in strong.items()}
    ordered=[v[0] for _,v in sorted(strong.items())]
    out['order_inversions']=sum(a>=b for i,a in enumerate(ordered) for b in ordered[i+1:])
    out['correct_count']=len(expected)==len(actual)
    out['completely_recovered_exact_bodies']=bool(expected) and len(expected)==len(actual)==out['exact_bodies']
    for i,e in enumerate(expected):
        a=actual[strong[i][0]] if i in strong else {}
        if e.get('parent_known'):
            out['parent_known']+=1
            p=e.get('parent_id')
            if a and (p is None or p in ids) and a.get('parent_id')==(None if p is None else ids[p]):
                out['parent_exact']+=1
        for key in ('author','timestamp'):
            if e.get(key+'_known'):
                out[key+'_known']+=1
                out[key+'_exact']+=bool(a) and norm(e.get(key))==norm(a.get(key))
            elif e.get(key+'_explicitly_absent'):
                out[key+'_explicitly_absent']+=1
                out[key+'_false_attribution']+=bool(a and a.get(key))
    if expected:
        # The pre-structured legacy extension has no reply records. Measure
        # emitted region body coverage independently of structured replies and
        # report it separately because metadata/controls can inflate text.
        ref_words=words('\n\n'.join(e['text'] for e in expected))
        rendered='\n\n'.join(d.get('text','') for d in discussion)
        ep,er,ef=score(ref_words,rendered)
        out.update(rendered_body_precision_sum=ep,rendered_body_recall_sum=er,
                   rendered_body_f1_sum=ef)
        # Gold and candidate are both concatenated reply bodies, not the
        # reader-facing region which may legitimately include titles/metadata.
        ref='\n\n'.join(e['text'] for e in expected)
        obs='\n\n'.join(a.get('text','') for a in actual)
        p,r,f=score(words(ref),obs)
        out.update(positive_body_pages=1,body_precision_sum=p,body_recall_sum=r,body_macro_f1_sum=f)
    # Gold marker exclusions are independent of body assignment. A separate
    # article may include quotations but never the actual attached reply body.
    arts=[d for d in result.get('documents',[]) if d['type']=='article' or d.get('selection')=='compatibility-fallback']
    article_text=norm('\n'.join(d.get('text','') for d in arts))
    discussion_text=norm('\n'.join(d.get('text','') for d in discussion))
    for t in targets:
        for marker in t.get('forbidden',[]):
            out['discussion_forbidden']+=1
            out['discussion_contamination']+=norm(marker) in discussion_text
    for t in case.get('documents',[]):
        if t['type']=='article':
            for marker in t.get('forbidden',[]):
                out['article_forbidden']+=1
                out['article_contamination']+=norm(marker) in article_text
    return out


def aggregate(rows):
    totals=Counter()
    for _,m in rows: totals.update(m)
    def fraction(n,d):return totals[n]/totals[d] if totals[d] else None
    return {**totals,'region_precision':fraction('region_matched','region_emitted'),
            'region_recall':fraction('region_matched','region_expected'),
            'reply_precision':fraction('identified_replies','emitted_replies'),
            'reply_recall':fraction('identified_replies','expected_replies'),
            'exact_body_recall':fraction('exact_bodies','expected_replies'),
            'body_macro_f1':fraction('body_macro_f1_sum','positive_body_pages'),
            'body_macro_precision':fraction('body_precision_sum','positive_body_pages'),
            'body_macro_recall':fraction('body_recall_sum','positive_body_pages'),
            'rendered_body_macro_precision':fraction('rendered_body_precision_sum','positive_body_pages'),
            'rendered_body_macro_recall':fraction('rendered_body_recall_sum','positive_body_pages'),
            'rendered_body_macro_f1':fraction('rendered_body_f1_sum','positive_body_pages')}


def paired_ci(base,candidate,seed=20261205,draws=5000):
    if len(base)!=len(candidate):raise ValueError('paired sample size mismatch')
    domain=defaultdict(list)
    for (d,b),(d2,c) in zip(base,candidate):
        if d!=d2:raise ValueError('paired domain mismatch')
        if b['positive_body_pages']!=c['positive_body_pages']:raise ValueError('paired scope mismatch')
        if b['positive_body_pages']:
            domain[d].append(c['body_macro_f1_sum']-b['body_macro_f1_sum'])
    groups=list(domain.values())
    if not groups:return None
    rng=random.Random(seed)
    samples=[]
    for _ in range(draws):
        sample=[x for g in rng.choices(groups,k=len(groups)) for x in g]
        samples.append(sum(sample)/len(sample))
    samples.sort(); flat=[x for g in groups for x in g]
    return {'paired_body_macro_f1_delta':sum(flat)/len(flat),'cluster_domains':len(groups),
            'ci95':[samples[int(.025*draws)],samples[int(.975*draws)-1]],'draws':draws}


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('manifest',type=Path)
    p.add_argument('--probe',nargs=2,action='append',required=True)
    p.add_argument('--partition',choices=['dev','validation','final'],required=True)
    p.add_argument('--sealed-sha')
    a=p.parse_args()
    raw=a.manifest.read_bytes()
    if a.partition=='final' and hashlib.sha256(raw).hexdigest()!=a.sealed_sha:
        p.error('frozen final admission requires exact sealed SHA')
    cases=json.loads(raw);root=a.manifest.resolve().parent
    if not cases or any(c.get('partition')!=a.partition for c in cases):
        p.error('wrong or empty partition')
    evaluated={}
    for label,binary in a.probe:
        data=[]
        groups=defaultdict(list)
        for s in range(0,len(cases),32):
            batch=cases[s:s+32]
            paths=[root/c['path'] for c in batch]
            for c,hp in zip(batch,paths):
                if hashlib.sha256(hp.read_bytes()).hexdigest()!=c['sha256']:
                    raise ValueError('input bytes mismatch')
                if a.partition=='final':
                    for d in c.get('documents',[]):
                        gp=root/d['gold']
                        if (gp.is_symlink() or not gp.resolve().is_relative_to(root) or
                                hashlib.sha256(gp.read_bytes()).hexdigest()!=d.get('reference_sha256')):
                            raise ValueError('sealed reference bytes mismatch')
            rows,_=probe([binary],paths)
            for c,r in zip(batch,rows):
                row=(c.get('publisher_family') or c['registrable_domain'],metrics(c,r));data.append(row)
                for k in ('all','type:'+str(c.get('page_type')),'lang:'+str(c.get('language'))):groups[k].append(row)
        evaluated[label]=data
        for k,rows in sorted(groups.items()):
            print(json.dumps({'tool':label,'partition':a.partition,'group':k,'domains':len({d for d,_ in rows}),**aggregate(rows)}))
    baseline=a.probe[0][0]
    for label,_ in a.probe[1:]:print(json.dumps({'pair':[baseline,label],**(paired_ci(evaluated[baseline],evaluated[label]) or {})}))
if __name__=='__main__':main()
