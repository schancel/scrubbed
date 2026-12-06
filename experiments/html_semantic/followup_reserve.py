#!/usr/bin/env python3
"""Build a second sealed article reserve from genuinely unused ISPRAS languages.

Histories are screened without extraction; only aggregate reports escape the
mode-0700 private cache. The source annotations were made independently of
Scrubbed. They label editorial text, not entire mixed-page discussion trees.
"""
import argparse
from collections import Counter
import json
import os
from pathlib import Path

from corpus_manifest import sha
from corpus_reserve import (admit, add_raw_identity, exclusion_inventory,
                            file_sha, original_source_inventory)
from corpus_verify import verify

OLD_LANGUAGES = frozenset('am ar bg fa ja ru so sw th uk ur vi zh-cn zh-tw russian'.split())
NEW_LANGUAGES = frozenset('ca dv my lo no tl si nl mk sl sk sq fi lt lv et el he id it hr hu ko tr'.split())


def rows(sources):
    for p in sources:
        lang = p.stem
        if lang not in NEW_LANGUAGES or lang in OLD_LANGUAGES:
            raise ValueError('not a fresh source language')
        source_hash = file_sha(p)
        for group in json.loads(p.read_text(encoding='utf-8')).values():
            for r in group:
                def values(key):
                    return list(dict.fromkeys(v['text'] for v in r['annotations']
                                              if v['label'] == key and v['text'].strip()))
                def one(key):
                    v = values(key)
                    return v[0] if len(v) == 1 else None
                body = r['html'].encode()
                gold = '\n\n'.join(values('text'))
                yield {'dataset':'ISPRAS-followup-language','dataset_id':r['uuid'],
                       'language':lang,'page_type':'article','url':r['url'],
                       'source_sha256':source_hash,
                       'source_revision':'2024-12-17 WebDAV snapshot',
                       'metadata':{'title':one('title'),'author':'; '.join(values('author')) or None,
                                   'publish_date':one('publication_date'),
                                   'modified_date':one('modification_date')}},body,gold


def screen_semantic_history(old, cache):
    provenance=[]
    # Include final bytes only for deduplication, not extraction or diagnosis.
    for name in ('labels/dev.json','labels/validation.json',
                 'final-reserve-v1/manifest.json','final-reserve-sealed-v2/manifest.json'):
        path=cache/name
        raw=path.read_bytes()
        entries=json.loads(raw)
        for row in entries:
            hp=(path.parent/row['path']).resolve()
            gp=(path.parent/row['gold']).resolve()
            add_raw_identity(old,row.get('url'),row.get('host') or row.get('registrable_domain'),
                             hp.read_bytes(),gp.read_text(encoding='utf-8'))
        provenance.append({'identity':name,'sha256':sha(raw),'rows':len(entries)})
    for source in sorted((cache/'ispras-new').glob('*.json')):
        # Include *all* old ISPRAS source rows, even previous rejected rows.
        count=0
        for records in json.loads(source.read_bytes()).values():
            for r in records:
                ref='\n\n'.join(dict.fromkeys(v['text'] for v in r['annotations']
                                             if v['label']=='text' and v['text'].strip()))
                add_raw_identity(old,r['url'],None,r['html'],ref)
                count+=1
        provenance.append({'identity':'historical-ispras-'+source.stem,
                           'sha256':file_sha(source),'rows':count})
    return provenance


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('source',type=Path)
    p.add_argument('output',type=Path)
    p.add_argument('old_bench',type=Path)
    p.add_argument('old_daniel',type=Path)
    p.add_argument('daniel_checkout',type=Path)
    p.add_argument('semantic_cache',type=Path)
    a=p.parse_args()
    if a.output.resolve().is_relative_to(Path(__file__).resolve().parents[2]):
        p.error('private output must be outside checkout')
    os.umask(0o077)
    old, original=exclusion_inventory(a.old_bench,a.old_daniel)
    original+=original_source_inventory(old,a.old_bench,a.daniel_checkout)
    history=screen_semantic_history(old,a.semantic_cache)
    a.output.mkdir(mode=0o700,parents=True,exist_ok=False)
    sources = sorted(a.source.glob('*.json'))
    admitted,rejected=admit(old, rows(sources),a.output)
    manifest=json.dumps(admitted,ensure_ascii=False,sort_keys=True,separators=(',',':')).encode()
    (a.output/'manifest.json').write_bytes(manifest)
    report={'manifest_sha256':sha(manifest),'rows':len(admitted),
            'domains':len({r['registrable_domain'] for r in admitted}),
            'languages':dict(Counter(r['language'] for r in admitted)),
            'source_hashes':{p.stem:file_sha(p) for p in sources},
            'historical_domains':len(old.domains),'historical_reference_hashes':len(old.references),
            'historical_manifests':original,'historical_semantic':history,'rejected':rejected,
            'extraction':'not run'}
    report['sealed_verification']=verify(a.output/'manifest.json',report['manifest_sha256'])
    (a.output/'reserve-report.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
    print(json.dumps({k:v for k,v in report.items() if k!='historical_manifests'},indent=2))


if __name__=='__main__':main()
