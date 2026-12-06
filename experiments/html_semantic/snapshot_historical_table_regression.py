#!/usr/bin/env python3
"""Derive a private, deterministic old-development table-bearing article sample.

This is a text-regression sample, not independent grid gold or a fresh holdout.
Source and reference rows are never printed or committed.
"""
from __future__ import annotations
import argparse, collections, hashlib, json, os
from pathlib import Path


def sha(data):return hashlib.sha256(data).hexdigest()


def snapshot(manifest:Path, cache:Path, out:Path, expected:str, cap:int=240):
    raw=manifest.read_bytes()
    if sha(raw)!=expected:
        raise ValueError('historical manifest digest mismatch')
    cache=cache.resolve(strict=True)
    if cap<1 or cap>1000:
        raise ValueError('invalid sample limit')
    out.mkdir(mode=0o700,parents=False,exist_ok=False)
    counts=collections.Counter();rows=[]
    for c in sorted(json.loads(raw), key=lambda r:r['sha256']):
        if c.get('partition')!='dev' or c.get('page_type')!='article' or not c.get('gold'):continue
        family=c['registrable_domain']
        if counts[family]>=2:continue
        path=Path(c['path']);gold=Path(c['gold'])
        if not path.is_absolute() or not gold.is_absolute() or path.is_symlink() or gold.is_symlink():continue
        if not (path.resolve().is_relative_to(cache) and gold.resolve().is_relative_to(cache)):continue
        if path.stat().st_size>1048576:continue
        source=path.read_bytes()
        if sha(source)!=c['sha256'] or b'<table' not in source.lower():continue
        reference=gold.read_bytes()
        if not reference.strip():continue
        i=len(rows);names=(f'p-{i:04}.html',f'g-{i:04}.txt')
        for name,data in zip(names,(source,reference)):
            p=out/name
            with os.fdopen(os.open(p,os.O_CREAT|os.O_EXCL|os.O_WRONLY,0o600),'wb') as f:f.write(data)
        row={k:c[k] for k in ('corpus','dataset','page_type','partition','registrable_domain','url','sha256') if k in c}
        row.update(path=names[0],gold=names[1],reference_sha256=sha(reference),
                   publisher_family=family,language=c.get('language','unknown'))
        rows.append(row);counts[family]+=1
        if len(rows)>=cap:break
    if not rows:raise ValueError('no eligible historical development records')
    payload=json.dumps(rows,sort_keys=True).encode()
    with os.fdopen(os.open(out/'manifest.json',os.O_CREAT|os.O_EXCL|os.O_WRONLY,0o600),'wb') as f:
        f.write(payload)
    return {'pages':len(rows),'family_proxies':len(counts),'manifest_sha256':sha(payload),
            'historical_manifest_sha256':expected,'derived_reference_hashes':len(rows),
            'independent_grid_gold':False}


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('historical_manifest',type=Path)
    p.add_argument('--cache-root',required=True,type=Path)
    p.add_argument('--out',required=True,type=Path)
    p.add_argument('--expected-manifest-sha256',required=True)
    p.add_argument('--cap',type=int,default=240)
    a=p.parse_args()
    try:
        print(json.dumps(snapshot(a.historical_manifest,a.cache_root,a.out,a.expected_manifest_sha256,a.cap),
                         sort_keys=True))
    except (OSError,TypeError,ValueError,KeyError):
        raise SystemExit('private historical snapshot failed; source details withheld') from None
