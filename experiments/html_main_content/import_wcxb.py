#!/usr/bin/env python3
"""Import WCXB's provided dev/test split and gold metadata into private storage."""
import argparse
import hashlib
import json
from pathlib import Path
from urllib.parse import urlsplit
def main():
    p=argparse.ArgumentParser()
    p.add_argument("checkout",type=Path)
    p.add_argument("output",type=Path)
    a=p.parse_args()
    a.output.mkdir(mode=0o700,parents=True)
    cases=[]
    for split in ("dev","test"):
        for f in sorted((a.checkout/split/"ground-truth").glob("*.json")):
            row=json.loads(f.read_text())
            gold=row["ground_truth"]
            raw=(a.checkout/split/"html"/(f.stem+".html")).read_bytes()
            stem=f"{split}-{f.stem}"
            url=row.get("url") or ""
            (a.output/(stem+".html")).write_text(raw.decode("utf-8",errors="replace"))
            (a.output/(stem+".gold.txt")).write_text(gold.get("main_content") or "")
            cases.append({"path":stem+".html","gold":stem+".gold.txt",
                          "split":"dev" if split=="dev" else "heldout",
                          "url":url,"host":(urlsplit(url).hostname or "").lower(),
                          "sha256":hashlib.sha256(raw).hexdigest(),"dataset":"WCXB",
                          "style":(row.get("_internal") or {}).get("page_type",{}).get("primary"),
                          "metadata":{k:gold.get(k) for k in ("title","author","publish_date")},
                          "with":gold.get("with") or [],"without":gold.get("without") or []})
    (a.output/"manifest.json").write_text(json.dumps(cases,ensure_ascii=False))
    print(len(cases),"pages")
if __name__=="__main__":main()
