#!/usr/bin/env python3
"""Import the local Zyte benchmark checkout into a private manifest."""
import argparse
import gzip
import hashlib
import json
from pathlib import Path
from urllib.parse import urlsplit
def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("checkout",type=Path)
    parser.add_argument("output",type=Path)
    args=parser.parse_args()
    args.output.mkdir(mode=0o700,parents=True)
    cases=[]
    for key,row in sorted(json.loads((args.checkout/"ground-truth.json").read_text()).items()):
        sources=list((args.checkout/"html").glob(key+"*"))
        if len(sources)!=1: raise ValueError("missing or ambiguous benchmark HTML")
        raw=gzip.decompress(sources[0].read_bytes())
        html=raw.decode("utf-8",errors="replace")
        host=(urlsplit(row["url"]).hostname or "").lower().removeprefix("www.")
        bucket=int(hashlib.sha256(host.encode()).hexdigest()[:8],16)%5
        stem=f"{len(cases):05d}"
        (args.output/(stem+".html")).write_text(html)
        (args.output/(stem+".gold.txt")).write_text(row["articleBody"])
        cases.append({"path":stem+".html","gold":stem+".gold.txt","split":"heldout" if bucket==0 else "dev",
                      "url":row["url"],"host":host,"sha256":hashlib.sha256(raw).hexdigest(),
                      "dataset":"Zyte","style":"Article"})
    (args.output/"manifest.json").write_text(json.dumps(cases))
    print(len(cases),"pages")
if __name__=="__main__":main()
