#!/usr/bin/env python3
"""Independent Persian validation supplement from pinned ordinary public captures."""
import argparse,json,os,pickle
from pathlib import Path
from collections import Counter
from corpus_manifest import sha
from corpus_reserve import add_raw_identity,admit
from annotate_multilingual_captures import annotate

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('raw',type=Path);p.add_argument('history',type=Path)
    p.add_argument('output',type=Path);p.add_argument('current_manifests',type=Path,nargs='+')
    a=p.parse_args();os.umask(0o077)
    if a.output.resolve().is_relative_to(Path(__file__).resolve().parents[2]):
        p.error('private output must be external')
    old=pickle.load(a.history.open('rb'))
    for m in a.current_manifests:
        for r in json.loads(m.read_bytes()):
            if 'gold' in r:
                add_raw_identity(old,r['url'],r['registrable_domain'],(m.parent/r['path']).read_bytes(),(m.parent/r['gold']).read_text())
            else:
                for doc in r['documents']:
                    add_raw_identity(old,r['url'],r['registrable_domain'],(m.parent/r['path']).read_bytes(),(m.parent/doc['gold']).read_text())
    rights='Radio Zamaneh original editorial text policy: CC noncommercial private local research only; no commercial republication or third-party media reuse'
    rows=[]
    for source in sorted(a.raw.glob('*.html')):
        ident=source.stem
        if not ident.isdigit():continue
        raw=source.read_bytes()
        r=dict(host='www.radiozamaneh.com',url=f'https://www.radiozamaneh.com/{ident}/',
          final_url=f'https://www.radiozamaneh.com/{ident}/',language='fa',publisher_family='Radio Zamaneh',
          rights=rights,capture_date='2026-12-05',partition='validation')
        row,gold=annotate(r,raw)
        # A join-control challenge cohort is predeclared, selected without
        # extractor outcomes. Every retained reference has literal ZWNJ.
        if '\u200c' not in gold:continue
        row['source_capture_path']=str(source.resolve())
        row['source_terms_sha256']=sha((a.raw/'zamaneh.terms').read_bytes())
        row['robots_sha256']=sha((a.raw/'www.radiozamaneh.com.robots').read_bytes())
        rows.append((row,raw,gold))
    a.output.mkdir(mode=0o700,parents=True,exist_ok=False)
    admitted,rejected=admit(old,rows,a.output)
    for r in admitted:r.update(partition='validation',split='validation',source_license=rights,
          label_basis='explicit source editor body units, no extractor outcome')
    raw=json.dumps(admitted,sort_keys=True,ensure_ascii=False,separators=(',',':')).encode()
    (a.output/'manifest.json').write_bytes(raw)
    refs=[(a.output/r['gold']).read_text() for r in admitted]
    report=dict(rows=len(admitted),manifest_sha256=sha(raw),domains=len({r['registrable_domain'] for r in admitted}),
             languages=dict(Counter(r['language'] for r in admitted)),zwnj=sum(x.count('\u200c') for x in refs),
             zwj=sum(x.count('\u200d') for x in refs),paragraphs=sum(len(x.split('\n\n')) for x in refs),
             structure=dict(Counter(s['role'] for r in admitted for s in r['structure_gold'])),
             rejected=rejected,extraction='not run')
    print(json.dumps(report,indent=2))

if __name__=='__main__':main()
