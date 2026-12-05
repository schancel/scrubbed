#!/usr/bin/env python3
"""Aggregate exact normalized metadata and snippets; no source text printed."""
import argparse
from collections import Counter
import json
from pathlib import Path
from compare_corpus import probe
def normalized(v):
    return " ".join((v or "").casefold().split())
def main():
    p=argparse.ArgumentParser()
    p.add_argument("manifest",type=Path)
    p.add_argument("binary",type=Path)
    p.add_argument("--split",choices=("dev","heldout"),required=True)
    a=p.parse_args()
    cases=[c for c in json.loads(a.manifest.read_text()) if c["split"]==a.split]
    root=a.manifest.resolve().parent
    counts=Counter()
    for start in range(0,len(cases),32):
        batch=cases[start:start+32]
        rows,_=probe([str(a.binary.resolve())],[root/c["path"] for c in batch])
        for c,row in zip(batch,rows):
            for k,expected in c.get("metadata",{}).items():
                if not isinstance(expected,str) or not expected.strip(): continue
                counts[k+"_expected"]+=1
                actual=normalized(row.get(k))
                wanted=normalized(expected)
                if k=="publish_date" and len(wanted)>=10:
                    actual,wanted=actual[:10],wanted[:10]
                counts[k+"_present"]+=bool(actual)
                counts[k+"_exact"]+=actual==wanted
            # These are availability/agreement proxies, not ground-truth
            # canonical/publisher identity or inferred language classification.
            if "canonical_url" in row:
                counts["canonical_url_pages"]+=1
                url=row["canonical_url"]
                counts["canonical_url_present"]+=bool(url)
                if c.get("url"):
                    counts["capture_url_available"]+=1
                    counts["canonical_capture_url_exact"]+=url==c["url"]
            if "site_name" in row:
                counts["site_name_pages"]+=1
                counts["site_name_present"]+=bool(row["site_name"])
            if "declared_language" in row and c.get("language"):
                counts["declared_language_expected"]+=1
                language=normalized(row["declared_language"]).split("-",1)[0]
                counts["declared_language_present"]+=bool(language)
                counts["declared_language_agrees"]+=language==c["language"].lower().split("-",1)[0]
            text=normalized(row["text"])
            for k in ("with","without"):
                for marker in c.get(k,[]):
                    if not isinstance(marker,str) or not marker.strip():continue
                    counts[k+"_total"]+=1
                    counts[k+"_correct"]+=((normalized(marker) in text)==(k=="with"))
    print(json.dumps(dict(counts)))
if __name__=="__main__":main()
