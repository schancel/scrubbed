#!/usr/bin/env python3
"""Import a local WebMainBench JSONL into a private, domain-split corpus.

No network access. Output contains third-party source and gold text: keep it
outside the repository. Stable hash split by host, excluding duplicate HTML.
"""
import argparse
import hashlib
import json
from pathlib import Path
from urllib.parse import urlsplit
from lxml import html as lhtml

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("jsonl", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--limit", type=int)
    args = parser.parse_args()
    root = args.output.resolve()
    if root.exists():
        raise SystemExit("output must be a new directory")
    root.mkdir(mode=0o700, parents=True)
    cases, seen = [], set()
    with args.jsonl.open() as stream:
        for line in stream:
            row = json.loads(line)
            body = row.get("html")
            gold_html = row.get("main_html")
            gold = row.get("groundtruth_content")
            if gold_html:
                try:
                    gold = " ".join(lhtml.fromstring(gold_html).itertext())
                except (ValueError, lhtml.etree.ParserError):
                    continue
            if not body or not gold: continue
            digest = hashlib.sha256(body.encode()).hexdigest()
            if digest in seen: continue
            seen.add(digest)
            url = row.get("url") or ""
            host = (urlsplit(url).hostname or "").lower().removeprefix("www.")
            if not host: continue
            bucket = int(hashlib.sha256(host.encode()).hexdigest()[:8], 16) % 5
            stem = f"{len(cases):05d}"
            (root / (stem + ".html")).write_text(body)
            (root / (stem + ".gold.txt")).write_text(gold)
            meta = row.get("meta") or {}
            cases.append({"path":stem+".html","gold":stem+".gold.txt",
                          "split":"heldout" if bucket == 0 else "dev",
                          "url":url,"sha256":digest,"dataset":"WebMainBench",
                          "track_id":row.get("track_id"),"host":host,
                          "language":meta.get("language"),"style":meta.get("style")})
            if args.limit and len(cases) >= args.limit: break
    (root / "manifest.json").write_text(json.dumps(cases, ensure_ascii=False))
    print(json.dumps({"pages":len(cases),"hosts":len({c["host"] for c in cases}),
                      "heldout":sum(c["split"]=="heldout" for c in cases)}))
if __name__ == "__main__":
    main()
