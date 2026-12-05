#!/usr/bin/env python3
"""Independent explicit source metadata evaluation; outputs aggregate counts only."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path
from datetime import datetime
import hashlib,json,re,subprocess,sys,unicodedata
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'html_main_content'))
from evaluate_locale_dates import gold_date
from evaluate_partial_replies import norm
from evaluate_complete_threads import private_probe

ALIASES={'language':'declared_language','publisher':'publisher_name'}
DATES={'publish_date','modified_date'}

def literal(value):
    return norm(value) if isinstance(value,str) else ''

def equivalent_date(a,b,lang):
    x,_=gold_date(a,lang)
    y,_=gold_date(b,lang)
    # The supported modern Gregorian day normalizer intentionally may not know
    # timezone-bearing ISO datetimes; validate the date prefix only when the
    # whole input has an explicit ISO datetime shape, not arbitrary text.
    def iso(v):
        if not isinstance(v,str):return None
        m=re.fullmatch(r'(\d{4}-\d{2}-\d{2})T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})?',v.strip())
        if not m:return None
        offset=re.search(r'[+-](\d{2}):(\d{2})$',v.strip())
        if offset and (int(offset.group(1))>23 or int(offset.group(2))>59):return None
        try:
            datetime.fromisoformat(v.strip().replace('Z','+00:00'))
        except ValueError:return None
        return gold_date(m.group(1),lang)[0]
    x=x or iso(a);y=y or iso(b)
    return x is not None, x is not None and y is not None and x==y

def field_counts(c,row):
    out=Counter();lang=(c.get('language') or 'unknown').split('-')[0]
    for key,value in c.get('metadata',{}).items():
        if not isinstance(value,str) or not value.strip():continue
        actual=row.get(key) if key in row else row.get(ALIASES.get(key,key))
        out[f'{key}:known']+=1
        out[f'{key}:present']+=bool(literal(actual))
        out[f'{key}:literal_exact']+=value==actual
        if key in DATES:
            comparable,exact=equivalent_date(value,actual,lang)
            out[f'{key}:day_comparable']+=comparable
            out[f'{key}:day_exact']+=exact
        elif key in ('language','declared_language'):
            # Language subtags are meaningful; compare case-insensitively only.
            out[f'{key}:normalized_exact']+=literal(value).casefold()==literal(actual).casefold()
        else:out[f'{key}:normalized_exact']+=literal(value)==literal(actual)
        if literal(actual):
            if key in DATES:
                comparable,exact=equivalent_date(value,actual,lang)
                out[f'{key}:incorrect_present']+=bool(comparable and not exact)
                out[f'{key}:incomparable_present']+=not comparable
            elif key in ('language','declared_language'):
                out[f'{key}:incorrect_present']+=literal(value).casefold()!=literal(actual).casefold()
            else:out[f'{key}:incorrect_present']+=literal(value)!=literal(actual)
    for key in c.get('metadata_explicit_absent',[]):
        if key in c.get('metadata',{}) and literal(c['metadata'][key]):raise ValueError('conflicting metadata gold')
        actual=row.get(key) if key in row else row.get(ALIASES.get(key,key))
        out[f'{key}:explicit_absent']+=1
        out[f'{key}:false_present_when_absent']+=bool(literal(actual))
    return out

def contextual_probe(binary,paths,batch):
    command=[binary,'--record-key-urls']
    for path,c in zip(paths,batch):
        url=c.get('final_url') or c['url']
        command.extend([str(path),url])
    try:
        proc=subprocess.run(command,capture_output=True,check=True,timeout=300)
        rows=[json.loads(x) for x in proc.stdout.splitlines()]
        if len(rows)!=len(paths):raise ValueError('native row count differs')
        return rows
    except (ValueError,OSError,subprocess.SubprocessError):
        raise RuntimeError('private native metadata failed') from None

def evaluate(manifest,modes,partition,context_modes=frozenset()):
    cases=json.loads(manifest.read_bytes());root=manifest.parent.resolve()
    if not cases or any(c.get('partition')!=partition for c in cases):raise ValueError('wrong partition')
    if partition=='final':raise ValueError('final requires coordinator-owned one-shot campaign')
    for label,binary in modes:
        groups=defaultdict(Counter)
        for i in range(0,len(cases),32):
            batch=cases[i:i+32];paths=[]
            for c in batch:
                p=root/c['path']
                if p.is_symlink() or not p.resolve().is_relative_to(root) or hashlib.sha256(p.read_bytes()).hexdigest()!=c['sha256']:
                    raise ValueError('input hash mismatch')
                paths.append(p)
            if label in context_modes:rows=contextual_probe(binary,paths,batch)
            else:rows,_=private_probe([binary],paths)
            for c,row in zip(batch,rows):
                v=field_counts(c,row)
                for g in ('all','lang:'+str(c.get('language')),'type:'+str(c.get('page_type'))):
                    groups[g].update(v);groups[g]['pages']+=1
        for k,v in sorted(groups.items()):print(json.dumps(dict(mode=label,group=k,**v),sort_keys=True))

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('manifest',type=Path);p.add_argument('--partition',required=True,choices=['dev','validation'])
    p.add_argument('--mode',action='append',required=True,nargs=2)
    p.add_argument('--context-mode',action='append',default=[])
    args=p.parse_args()
    try:evaluate(args.manifest,args.mode,args.partition,set(args.context_mode))
    except (ValueError,RuntimeError,OSError,subprocess.SubprocessError):raise SystemExit('private metadata evaluation failed; no case diagnostics') from None

if __name__=='__main__':main()
