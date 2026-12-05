#!/usr/bin/env python3
"""Group existing private manifests by domain, exact HTML and reference text.
Never move previously held-out groups into tuning. Output private manifests.
"""
import argparse
import hashlib
import json
from pathlib import Path
from collections import Counter
from publicsuffix2 import get_sld

def main():
    p = argparse.ArgumentParser()
    p.add_argument("output", type=Path)
    p.add_argument("manifests", type=Path, nargs="+")
    a = p.parse_args()
    rows, parents, keys = [], [], {}
    def find(i):
        while parents[i] != i:
            parents[i] = parents[parents[i]]
            i = parents[i]
        return i
    for m in a.manifests:
        for entry in json.loads(m.read_text()):
            c = dict(entry)
            for k in ("path", "gold"):
                c[k] = str((m.resolve().parent / c[k]).resolve())
            c["corpus"] = m.parent.name
            host = c.get("host") or ""
            domain = get_sld(host, strict=True) if host else None
            c["registrable_domain"] = domain
            ref = " ".join(Path(c["gold"]).read_text().casefold().split())
            i = len(rows)
            rows.append(c); parents.append(i)
            groups = [("html", c.get("sha256")), ("domain", domain),
                      ("reference", hashlib.sha256(ref.encode()).hexdigest() if ref else None)]
            for kind, value in groups:
                if not value: continue
                key = (kind,value)
                if key in keys: parents[find(i)] = find(keys[key])
                else: keys[key] = i
    reserved = {find(i) for i,c in enumerate(rows) if c["split"] == "heldout"}
    members = {}
    for i,c in enumerate(rows): members.setdefault(find(i),[]).append(c)
    a.output.mkdir(mode=0o700, parents=True, exist_ok=False)
    result = {"dev":[], "validation":[], "previous_holdout":[]}
    seen = set()
    for root, group in sorted(members.items()):
        identity = min(c["sha256"] for c in group)
        split = "previous_holdout" if root in reserved else (
            "validation" if int(identity[:8],16)%5 == 0 else "dev")
        for c in group:
            digest=c["sha256"]
            if digest in seen: continue
            seen.add(digest)
            c["original_split"] = c["split"]
            c["split"] = "dev" if split == "dev" else "heldout"
            result[split].append(c)
    for name, cases in result.items():
        (a.output/(name+".json")).write_text(json.dumps(cases))
    print(json.dumps({name:len(cases) for name,cases in result.items()}))
if __name__ == "__main__":main()
