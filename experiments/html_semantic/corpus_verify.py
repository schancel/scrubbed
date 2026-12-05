#!/usr/bin/env python3
"""Verify sealed private source/reference bytes without extraction or raw logging."""
import argparse
import json
from pathlib import Path
from corpus_manifest import sha


def checked_file(root, value):
    p = (root / value)
    if p.is_symlink():
        raise ValueError("private record references a symlink")
    p = p.resolve()
    if not p.is_relative_to(root) or not p.is_file():
        raise ValueError("private record source missing or outside reserve")
    return p.read_bytes()


def verify(manifest, expected_sha):
    raw = manifest.read_bytes()
    if sha(raw) != expected_sha:
        raise ValueError("sealed manifest hash mismatch")
    rows = json.loads(raw)
    if not rows or any(r.get("partition") != "final" or r.get("split") != "heldout" for r in rows):
        raise ValueError("sealed final partition required")
    root = manifest.resolve().parent
    for r in rows:
        if sha(checked_file(root,r["path"])) != r["sha256"]:
            raise ValueError("sealed HTML hash mismatch")
        if r.get("documents"):
            for d in r["documents"]:
                if checked_file(root,d["gold"]) != "\n\n".join(d["required"]).encode():
                    raise ValueError("sealed authored reference mismatch")
        elif sha(checked_file(root,r["gold"])) != r["reference_sha256"]:
            raise ValueError("sealed reference hash mismatch")
    return {"manifest_sha256":expected_sha,"rows":len(rows),
            "domains":len({r["registrable_domain"] for r in rows}),"verified_source_bytes":True,
            "extraction":"not run"}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("manifest",type=Path)
    p.add_argument("sha256")
    a=p.parse_args()
    print(json.dumps(verify(a.manifest,a.sha256)))


if __name__=="__main__":
    main()
