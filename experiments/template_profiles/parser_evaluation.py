#!/usr/bin/env python3
"""Development-only native parser template experiment. Aggregate output only.

The native probe sends text through an explicit private pipe; this process
converts it to token-overlap diagnostics and hashes, never persists/logs it.
The profile contains no text or per-text hash (only counts). The experiment
does not modify the extracted document or change any production default.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path
import re
import os
import subprocess
import tempfile
from urllib.parse import urlsplit
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'html_main_content'))
from compare_corpus import words

VERSION = 'parser-template-profile:v2'
PROBE_VERSION = 'lexbor-selected-direct-children:v1'
SIZES = (2, 3, 5, 10, 20)
MAX_SIGNATURES = 4096
MAX_PROFILE_BYTES = 512 * 1024
RECURRENCE = 0.66


def sha(data):
    return hashlib.sha256(data if isinstance(data, bytes) else data.encode()).hexdigest()


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(',', ':'), ensure_ascii=True).encode()


def source_scope(url):
    p = urlsplit(url or '')
    if p.scheme not in ('http', 'https') or not p.hostname or p.username or p.password:
        return None
    origin = f'{p.scheme}://{p.hostname.lower()}' + (f':{p.port}' if p.port else '')
    # Path-derived family: stable first path component, not article slug/date.
    parts = [s for s in p.path.split('/') if s]
    first = parts[0].lower() if parts else ''
    family = first if re.fullmatch(r'[a-z][a-z0-9_-]{0,23}', first) and first.count('-') < 2 else '{dynamic}'
    return sha(origin), sha(family), sha(p.path)


def probe(binary, pages):
    rows = []
    for start in range(0, len(pages), 16):
        batch = pages[start:start+16]
        # Never write raw probe output to disk, terminal, or exception message.
        result = subprocess.run([str(binary), '--private-pipe', *[str(p['path']) for p in batch]],
                                check=True, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=90)
        if len(result.stdout) > 32*1024*1024:
            raise ValueError('private probe output bound exceeded')
        parsed = [json.loads(line) for line in result.stdout.splitlines()]
        if len(parsed) != len(batch): raise ValueError('parser result count mismatch')
        for p, row in zip(batch, parsed):
            out = {**p, 'status': row['status'], 'layout': sha(row.get('layout','')), 'blocks': []}
            gold = words(p['gold'].read_text()) if p.get('gold') else Counter()
            for b in row.get('blocks', []):
                normalized = ' '.join(b.pop('text').split())
                tokens = words(normalized)
                count = sum(tokens.values())
                # Exact normalized text preserves word order; digest stays in private memory.
                text_hash = sha(normalized)
                overlap = sum((tokens & gold).values()) / max(1,count)
                if p.get('authored'):
                    labels = {label for label in ('content','chrome') if 'marker'+label in tokens}
                    label = labels.pop() if len(labels)==1 else 'ambiguous'
                else:
                    label = ('content' if overlap >= .9 else 'chrome' if overlap <= .1 else 'ambiguous') if gold and count >= 4 else 'ambiguous'
                out['blocks'].append({'sig': sha(b['signature']), 'textHash': text_hash, 'label': label,
                    'tokens': count, 'chrome': b['chrome'], 'preserve': b['preserve'] or (count>=25 and not b['highLinks']),
                    'edge':b['edge'], 'lowDensity':b['lowDensity'], 'highLinks':b['highLinks']})
            rows.append(out)
    return rows


def validate_profile_bytes(data):
    if len(data)>MAX_PROFILE_BYTES:raise ValueError("profile cap")
    profile=json.loads(data)
    if set(profile)!={"version","probeVersion","scope","options","training","evidence","evidenceSha256","identity"}:raise ValueError("profile fields")
    if profile["probeVersion"]!=PROBE_VERSION:raise ValueError("probe version")
    if canonical(profile)!=data:raise ValueError("noncanonical profile")
    identity=profile["identity"]; body={k:v for k,v in profile.items() if k!="identity"}
    if profile["version"]!=VERSION or identity!=sha(canonical(body)):raise ValueError("profile identity")
    if profile["evidenceSha256"]!=sha(canonical(profile["evidence"])):raise ValueError("evidence identity")
    k=profile["options"]["minimumPages"]; training=profile["training"]
    if profile["options"]!={"minimumPages":k,"recurrence":RECURRENCE,"scoreThreshold":3,"presenceVeto":"structured-descendants+substantive-nonlink:v2"}:raise ValueError("profile options")
    digest=lambda v:isinstance(v,str) and re.fullmatch(r"[0-9a-f]{64}",v) is not None
    if set(profile["scope"])!={"originSha256","familySha256","layoutSha256"} or not all(digest(v) for v in profile["scope"].values()):raise ValueError("scope identity")
    if any(set(r)!={"id","digest","pathSha256","sourceLicense"} or not all(digest(r[key]) for key in ("id","digest","pathSha256")) or r["sourceLicense"] not in ("authored-redistributable","private-development-cache:no-redistribution") for r in training):raise ValueError("training provenance")
    if training!=sorted(training,key=lambda r:r["id"]) or not all(digest(key) for key in profile["evidence"]):raise ValueError("canonical evidence")
    if type(k) is not int or k not in SIZES or len(training)!=k or len({r["id"] for r in training})!=k or len({r["digest"] for r in training})!=k or len({r["pathSha256"] for r in training})!=k:raise ValueError("training identity")
    if len(profile["evidence"])>MAX_SIGNATURES or any(type(count) is not int or type(variation) is not int or not (1<=count<=k and 1<=variation<=count) for count,variation in profile["evidence"].values()):raise ValueError("bounded evidence")
    return profile


def freeze(training, k):
    if len(training) != k or len({x['id'] for x in training}) != k or len({x['digest'] for x in training}) != k or len({x['pathId'] for x in training}) != k:
        return None
    if len({(x['origin'],x['family'],x['layout']) for x in training}) != 1:
        return None
    counts=Counter(); variants=defaultdict(set); exact=Counter()
    for page in training:
        counts.update({b['sig'] for b in page['blocks']})
        exact.update({(b['sig'],b['textHash']) for b in page['blocks']})
        page_variants=defaultdict(set)
        for b in page['blocks']: page_variants[b['sig']].add(b['textHash'])
        # One vote for the page-level set of variants, so variation <= k.
        for sig, hashes in page_variants.items(): variants[sig].add(sha(canonical(sorted(hashes))))
    if len(counts)>MAX_SIGNATURES: return None
    origin,family,layout=(training[0][key] for key in ('origin','family','layout'))
    profile={'version':VERSION,'probeVersion':PROBE_VERSION,'scope':{'originSha256':origin,'familySha256':family,'layoutSha256':layout},
        'options':{'minimumPages':k,'recurrence':RECURRENCE,'scoreThreshold':3,'presenceVeto':'structured-descendants+substantive-nonlink:v2'},
        'training':sorted([{'id':p['id'],'digest':p['digest'],'pathSha256':p['pathId'],'sourceLicense':p['license']} for p in training],key=lambda p:p['id']),
        'evidence':{s:[counts[s],len(variants[s])] for s in sorted(counts)}}
    profile['evidenceSha256']=sha(canonical(profile['evidence']))
    profile['identity']=sha(canonical(profile))
    if len(canonical(profile))>MAX_PROFILE_BYTES:return None
    # exact hashes are deliberately private in-memory baseline state, not profile fields.
    return validate_profile_bytes(canonical(profile)),exact


def scope_matches(profile,page):
    scope=profile['scope']
    return (scope['originSha256'],scope['familySha256'],scope['layoutSha256']) == (page['origin'],page['family'],page['layout'])


def rule(page, b, frozen, exact_two=False):
    if frozen is None:return False,'insufficient'
    profile, exact=frozen
    if not scope_matches(profile,page):return False,'unknown-or-drift'
    if any(x['id']==page['id'] or x['digest']==page['digest'] or x['pathSha256']==page['pathId'] for x in profile['training']):
        return False,'training-page'
    k=profile['options']['minimumPages']; n,var=profile['evidence'].get(b['sig'],(0,0))
    # Explicit independent chrome cue is mandatory. Recurrence alone, edge
    # position or link density alone cannot delete material.
    score=2*int(b['chrome'])+int(b['edge'])+int(b['lowDensity'])+int(b['highLinks'])
    if var/k>=RECURRENCE and score>0:score-=1
    if b['preserve']:return False,'preservation-veto'
    if not b['chrome'] or score<3:return False,'weak-independent-evidence'
    repeat=(exact.get((b['sig'],b['textHash']),0)==2) if exact_two else n/k>=RECURRENCE
    return (repeat,'profile+context' if repeat else 'insufficient-recurrence')


def independent(b):
    return b['chrome'] and not b['preserve'] and (2+int(b['edge'])+int(b['lowDensity'])+int(b['highLinks'])>=3)


def record(stats,name,p,b,removed,reason):
    a=stats[name]; label=b['label']; a[f'blocks:{label}']+=1
    a[f'reason:{reason}']+=1; a[f'removed:{label}']+=int(removed)
    a[f'tokens:{label}']+=b['tokens']; a[f'removedTokens:{label}']+=b['tokens']*int(removed)


def summarize(stats):
    out={}
    for name,c in sorted(stats.items()):
        a=dict(c); tp=c['removed:chrome']; fp=c['removed:content']; tn=c['blocks:content']-fp
        a['proxyChromePrecision']=tp/(tp+fp) if tp+fp else None
        a['proxyChromeRecall']=tp/c['blocks:chrome'] if c['blocks:chrome'] else None
        a['proxyContentRetention']=tn/c['blocks:content'] if c['blocks:content'] else None
        out[name]=a
    return out


def run(rows, profile_dir=None):
    groups=defaultdict(list); unknown=[]; status=Counter(x['status'] for x in rows)
    for p in rows:
        if p['status']!='selected':continue
        # Reserve entire registrable domains as unknown within development.
        if p.get('unknownDomain'):unknown.append(p);continue
        groups[(p['origin'],p['family'],p['layout'])].append(p)
    stats=defaultdict(Counter); counts=Counter(); profiles=[]; representative=None
    counts['selectedKnownDomains']=len({p['domainId'] for ps in groups.values() for p in ps})
    counts['selectedUnknownDomains']=len({p['domainId'] for p in unknown})
    assert not ({p['domainId'] for ps in groups.values() for p in ps} & {p['domainId'] for p in unknown})
    # Deterministic same-family frozen training order, no outcome-based selection.
    for group in sorted(groups):
        ps=sorted(groups[group],key=lambda p:p['id']); held=max(1,len(ps)//5)
        if len(ps)<3:counts['familiesTooSmall']+=1;continue
        train=ps[:-held]; test=ps[-held:]
        counts['sameFamilyHeldoutPages']+=len(test);counts['familiesWithTest']+=1
        common20=freeze(train[:20],20) is not None
        for k in SIZES:
            frozen=freeze(train[:k],k)
            if frozen is None:counts[f'noProfile{k}']+=1;continue
            counts[f'profiles{k}']+=1; counts[f'eligibleHeldoutPages{k}']+=len(test)
            profile,_=frozen;profiles.append(profile)
            if profile_dir is not None:
                target=profile_dir/(profile['identity']+'.json'); data=canonical(profile)
                if target.exists():
                    if target.is_symlink() or target.read_bytes()!=data:raise ValueError('existing profile differs')
                else:
                    if sum(1 for _ in profile_dir.glob('*.json'))>=1024:raise ValueError('profile directory count cap')
                    fd=os.open(target,os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
                    with os.fdopen(fd,'wb') as f:f.write(data)
                assert validate_profile_bytes(target.read_bytes())==profile
            if representative is None:representative=frozen
            # Reverse training order must not affect canonical identity.
            assert freeze(list(reversed(train[:k])),k)[0]==profile
            for p in test:
                assert scope_matches(profile,p)
                for b in p['blocks']:
                    record(stats,f'keepAll{k}',p,b,False,'baseline')
                    record(stats,f'independentContext{k}',p,b,independent(b),'independent')
                    remove,reason=rule(p,b,frozen);record(stats,f'structuralContext{k}',p,b,remove,reason)
                    lang=p.get('language','authored')
                    record(stats,f'language:{lang}:structuralContext{k}',p,b,remove,reason)
                    record(stats,f'language:{lang}:independentContext{k}',p,b,independent(b),'independent')
                    # Recurrence-only is diagnostic counterfactual, NEVER an actual decision.
                    observed=profile['evidence'].get(b['sig'],[0,0])[0]/k>=RECURRENCE
                    record(stats,f'recurrenceOnlyDiagnostic{k}',p,b,observed,'diagnostic')
                    if common20:
                        # Common cohort avoids attributing different eligible-family mix to k.
                        record(stats,f'common20StructuralContext{k}',p,b,remove,reason)
                        record(stats,f'common20IndependentContext{k}',p,b,independent(b),'independent')
                    if k==2:
                        remove,reason=rule(p,b,frozen,True);record(stats,'exactTwoContext',p,b,remove,reason)
    for p in unknown:
        counts['domainDisjointPages']+=1
        for b in p['blocks']:
            remove,reason=rule(p,b,representative);assert not remove
            record(stats,'unknownDomainFallback',p,b,remove,reason)
    return {'status':dict(status),'counts':dict(counts),'metrics':summarize(stats),'profileSetSha256':sha(canonical(sorted(p['identity'] for p in profiles))),
            'profileMaxBytes':max((len(canonical(p)) for p in profiles),default=0)}


def read_manifests(files,limit):
    allrows=[]; seen_content=set();seen_url=set(); counts=Counter()
    for path in sorted(files):
        rows=json.loads(path.read_text());assert all(r['split']=='dev' for r in rows),'development manifests only'
        for r in rows:
            if str(r.get('style','')).lower()!='article':continue
            scope=source_scope(r.get('url'));domain=r.get('registrable_domain') or r.get('host')
            if not scope or not domain:continue
            src=(path.parent/r['path']).resolve();gold=(path.parent/r['gold']).resolve()
            if not src.is_file() or not gold.is_file():counts['fileMissing']+=1;continue
            if src.stat().st_size>1024*1024:counts['rawTooLarge']+=1;continue
            digest=sha(src.read_bytes());urlid=sha(r['url'])
            if r.get('sha256') and r['sha256']!=digest:counts['digestMismatch']+=1;continue
            if digest in seen_content or urlid in seen_url:counts['duplicate']+=1;continue
            seen_content.add(digest);seen_url.add(urlid)
            origin,family,pathid=scope
            allrows.append({'id':urlid,'digest':digest,'origin':origin,'family':family,'pathId':pathid,'path':src,'gold':gold,
                'domainId':sha(domain),'unknownDomain':int(sha(domain)[:8],16)%5==0,'language':r.get('language') or 'unknown','license':'private-development-cache:no-redistribution'})
    # Same deterministic per-scope maximum before parsing, unselected rows counted.
    scope_groups=defaultdict(list)
    for r in allrows:scope_groups[(r['origin'],r['family'])].append(r)
    selected=[]
    for _,rs in sorted(scope_groups.items()):selected.extend(sorted(rs,key=lambda r:r['id'])[:limit])
    counts['admittedBeforePerScopeCap']=len(allrows);counts['selected']=len(selected)
    return selected,dict(counts)


def authored(binary):
    # Explicitly independent human-authored truth via marker names, without data-* feature hints.
    with tempfile.TemporaryDirectory(prefix='template-profile-authored-') as tmp:
        root=Path(tmp); pages=[]
        for domain in ('same','unknown'):
            for i in range(25 if domain=='same' else 3):
                text=f'<html><body><main><article><h1>markercontent Editorial headline {i}</h1><p>markercontent This independent local council report {i} explains the substantive annual public budget and community service in clear detail. Citizens attended the hearing, examined the evidence and debated the published proposals. This paragraph contains enough substantive descriptive language to select the actual article rather than site furniture.</p><p>markercontent A second substantive section explains how the proposed budget will improve existing roads and schools, with detailed context on local public services, transport and regional priorities. Officials presented annual figures and the community debated implementation in a meeting.</p><div class="account"><a>markerchrome Subscribe today</a></div><blockquote>markercontent The chair repeats a legitimate civic notice with unchanged wording.</blockquote><div class="related"><a>markerchrome Related item {i}</a></div><div class="related"><p>markercontent Our recurring series records the community discussion of the civic budget, preserves the council arguments and provides substantive background on how prior public notices relate to the current proposal.</p></div><table><tr><td>markercontent Recurring public-service table</td><td>Open hours</td></tr></table><footer>markerchrome Site footer notice</footer></article></main></body></html>'
                path=root/f'{domain}-{i}.html';path.write_text(text)
                pages.append({'id':sha(f'{domain}:{i}'),'digest':sha(text),'origin':sha(domain),'family':sha('articles'),'pathId':sha(f'/{domain}/{i}'),'path':path,'gold':None,'authored':True,'domainId':sha(domain),'unknownDomain':domain=='unknown','license':'authored-redistributable'})
        rows=probe(binary,pages);report=run(rows)
        assert report['counts']['profiles20']>=1, report['counts']
        for k in SIZES:
            metrics=report['metrics'][f'structuralContext{k}']
            assert metrics.get('removed:content',0)==0, report['metrics']
            assert metrics.get('removed:chrome',0)==15 and metrics.get('blocks:content',0)==30 and metrics.get('blocks:chrome',0)==15, metrics
        assert report['metrics']['unknownDomainFallback'].get('removed:chrome',0)==0
        selected=sorted([p for p in rows if not p['unknownDomain']],key=lambda p:p['id'])
        fixed=freeze(selected[:20],20); held=selected[-1]; block=next(b for b in held['blocks'] if b['chrome'])
        # Preserve evidence on changed layout, duplicate path/digest, and training-page replay.
        assert rule({**held,'layout':sha('new-layout')},block,fixed)==(False,'unknown-or-drift')
        assert freeze(selected[:19]+[selected[0]],20) is None
        assert freeze(selected[:19]+[{**selected[19],'digest':selected[0]['digest']}],20) is None
        assert rule(selected[0],block,fixed)==(False,'training-page')
        # Structural decision is replayed from canonical profile bytes alone.
        restored=(validate_profile_bytes(canonical(fixed[0])),Counter())
        assert all(rule(held,b,restored)==rule(held,b,fixed) for b in held['blocks'])
        assert all(p['metrics'][f'structuralContext{k}']['removed:content']==0 for p in [report] for k in SIZES)
        # Canonical record rejects corruption; labels cannot influence its identity.
        assert freeze([{**p,'blocks':[{**b,'label':'poison'} for b in p['blocks']]} for p in selected[:20]],20)[0]==fixed[0]
        corrupt={**fixed[0],'identity':'0'*64}
        try:validate_profile_bytes(canonical(corrupt));raise AssertionError('accepted corrupt profile')
        except ValueError:pass
        for wrong_count in (True, 1.5):
            wrong={**fixed[0], 'evidence':dict(fixed[0]['evidence'])}
            key=next(iter(wrong['evidence']))
            wrong['evidence'][key]=[wrong_count,1]
            wrong['evidenceSha256']=sha(canonical(wrong['evidence']))
            wrong['identity']=sha(canonical({k:v for k,v in wrong.items() if k!='identity'}))
            try:validate_profile_bytes(canonical(wrong));raise AssertionError('accepted noninteger evidence count')
            except ValueError:pass
        report['authoredBoundaryChecks']=['integer-evidence','frozen-bytes-replay','canonical-corruption','label-poison','layout-drift','duplicate-id','duplicate-digest','training-page','unknown-domain','reversed-profile-identity']
        return report


def main():
    ap=argparse.ArgumentParser();ap.add_argument('--probe',type=Path,required=True);ap.add_argument('--manifest',type=Path,action='append',default=[]);ap.add_argument('--per-scope-cap',type=int,default=30);ap.add_argument('--profile-dir',type=Path,help='Optional private profile artifact directory (no raw text)');a=ap.parse_args()
    if not 25<=a.per_scope_cap<=100:ap.error('per-scope cap 25..100')
    if a.profile_dir:
        a.profile_dir.mkdir(mode=0o700,parents=True,exist_ok=True)
        if a.profile_dir.is_symlink() or a.profile_dir.stat().st_mode&0o077:ap.error('private profile directory required')
    result={'authored':authored(a.probe)}
    if a.manifest:
        rows,admission=read_manifests(a.manifest,a.per_scope_cap); result['development']={'admission':admission,'manifestSha256':sorted(sha(p.read_bytes()) for p in a.manifest),**run(probe(a.probe,rows),a.profile_dir)}
    print(json.dumps(result,sort_keys=True,indent=2))
if __name__=='__main__':main()
