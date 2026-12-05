#!/usr/bin/env python3
"""Reserve a fresh news benchmark without evaluating extraction outputs."""
import argparse
import hashlib
import json
from pathlib import Path
from urllib.parse import urlsplit
from publicsuffix2 import get_sld

def digest(text):
    return hashlib.sha256(text.encode()).hexdigest()

def reference_hash(text):
    return digest(" ".join(text.casefold().split()))

def main():
    p=argparse.ArgumentParser()
    p.add_argument("checkout",type=Path)
    p.add_argument("output",type=Path)
    p.add_argument("existing",type=Path,nargs="+")
    a=p.parse_args()
    domains, hashes, refs = set(), set(), set()
    for m in a.existing:
        for r in json.loads(m.read_text()):
            domain = r.get("registrable_domain") or (get_sld(r.get("host") or "", strict=True) if r.get("host") else None)
            if domain: domains.add(domain)
            hashes.add(r["sha256"])
            refs.add(reference_hash((m.parent/r["gold"]).read_text()))
    a.output.mkdir(mode=0o700,parents=True)
    cases=[]
    excluded=0
    for row in json.loads((a.checkout/"news_articles.json").read_text()):
        url=row["link"]
        host=(urlsplit(url).hostname or "").lower()
        domain=get_sld(host,strict=True)
        source=(a.checkout/"html"/(row["html_file"]+".html")).resolve()
        if not source.is_relative_to(a.checkout.resolve()): raise ValueError("invalid input path")
        body=source.read_text(errors="replace")
        gold=row["text"]
        h=digest(body); ref=reference_hash(gold)
        if not domain or domain in domains or h in hashes or ref in refs:
            excluded+=1;continue
        hashes.add(h);refs.add(ref)
        stem=f"{len(cases):04d}"
        (a.output/(stem+".html")).write_text(body)
        (a.output/(stem+".gold.txt")).write_text(gold)
        authors=row.get("authors")
        if isinstance(authors,list): authors="; ".join(str(x) for x in authors)
        cases.append({"path":stem+".html","gold":stem+".gold.txt",
                      "split":"heldout","dataset":"news-2023","style":"Article",
                      "url":url,"host":host,"registrable_domain":domain,"sha256":h,
                      "metadata":{"title":row.get("title"),"author":authors,"publish_date":row.get("date")}})
    (a.output/"manifest.json").write_text(json.dumps(cases))
    print(json.dumps({"reserved":len(cases),"excluded":excluded,"domains":len({c["registrable_domain"] for c in cases})}))
if __name__=="__main__":main()
