#!/usr/bin/env python3
"""Import released multilingual annotations, using a single domain split."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
from urllib.parse import urlsplit
from publicsuffix2 import get_sld

def digest(s): return hashlib.sha256(s.encode()).hexdigest()
def norm(s): return " ".join(s.casefold().split())

def main():
    p=argparse.ArgumentParser()
    p.add_argument("output",type=Path)
    p.add_argument("--source",type=Path,action="append",required=True)
    p.add_argument("--existing",type=Path,action="append",required=True)
    a=p.parse_args()
    domains, hashes, references=set(),set(),set()
    for m in a.existing:
        for r in json.loads(m.read_text()):
            host=r.get("host") or ""
            domain=r.get("registrable_domain") or (get_sld(host,strict=True) if host else None)
            if domain: domains.add(domain)
            hashes.add(r["sha256"])
            references.add(digest(norm((m.parent/r["gold"]).read_text())))
    a.output.mkdir(mode=0o700,parents=True)
    cases={"dev":[],"validation":[],"final":[]}
    counts=Counter()
    for source in a.source:
        lang=source.stem.removeprefix("ispras-")
        for rows in json.loads(source.read_text()).values():
            for row in rows:
                host=(urlsplit(row["url"]).hostname or "").lower()
                domain=get_sld(host,strict=True)
                labels=row["annotations"]
                def values(kind):
                    return list(dict.fromkeys(l["text"] for l in labels if l["label"]==kind and l["text"].strip()))
                # Annotation text nodes may include overlapping subtrees;
                # retain explicit texts in dataset order, deduplicate exact
                # repeated labels, and report this as reference text not DOM.
                gold="\n\n".join(values("text"))
                body=row["html"]
                h=digest(body); ref=digest(norm(gold))
                if not domain or not gold.strip() or domain in domains or h in hashes or ref in references:
                    counts[(lang,"excluded")]+=1;continue
                hashes.add(h);references.add(ref)
                bucket=int(digest(domain)[:8],16)%10
                split="final" if bucket==0 else "validation" if bucket in (1,2) else "dev"
                stem=f"{lang}-{len(cases[split])}-{split}"
                (a.output/(stem+".html")).write_text(body)
                (a.output/(stem+".gold.txt")).write_text(gold)
                def single(kind):
                    v=values(kind);return v[0] if len(v)==1 else None
                cases[split].append({"path":stem+".html","gold":stem+".gold.txt",
                    "split":"dev" if split=="dev" else "heldout","dataset":"ISPRAS-multilingual",
                    "style":"Article","language":lang,"host":host,"registrable_domain":domain,
                    "url":row["url"],"sha256":h,"dataset_id":row["uuid"],
                    "metadata":{"title":single("title"),"author":"; ".join(values("author")) or None,
                    "publish_date":single("publication_date"),"modified_date":single("modification_date")}})
                counts[(lang,split)]+=1
    for split,rows in cases.items():
        (a.output/(split+".json")).write_text(json.dumps(rows,ensure_ascii=False))
    print(json.dumps({lang+":"+split:n for (lang,split),n in sorted(counts.items())}))
if __name__=="__main__":main()
