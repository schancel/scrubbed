#!/usr/bin/env python3
"""Freeze semantic page-type evaluation views of existing private dev/validation."""
import argparse
from collections import Counter
import hashlib
import json
import os
from pathlib import Path

PRIMARY = ("article", "forum", "listing", "collection", "documentation", "product", "service")
PRESENCE = ("article", "discussion", "listing", "collection", "documentation", "product",
            "service", "liveblog", "table")
NEWS = {"Zyte", "ISPRAS-multilingual", "ISPRAS-Russian", "DAnIEL-v2.1"}
SOURCE_DIRS = ("optimization-split-v1", "optimization-arabic-v1", "optimization-chinese-v1",
               "optimization-russian-v1", "optimization-multilingual-v1")


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def labeled(row):
    dataset = row.get("dataset")
    style = row.get("style")
    primary = None
    basis = "unannotated-primary"
    if dataset == "WCXB" and style in PRIMARY:
        primary, basis = style, "dataset-primary-label"
    elif dataset in NEWS and style == "Article":
        primary, basis = "article", "dataset-article-label"
    presence = dict.fromkeys(PRESENCE)
    if primary:
        presence["discussion" if primary == "forum" else primary] = True
    # No negative label can be inferred merely from another positive primary.
    return primary, presence, basis


def make_view(sources, partition):
    rows, provenance = [], []
    excluded_unknown_domain = 0
    for manifest in sources:
        raw = manifest.read_bytes()
        source_rows = json.loads(raw)
        expected = "dev" if partition == "dev" else "heldout"
        if not source_rows or any(r.get("split") != expected for r in source_rows):
            raise ValueError("unexpected source split")
        provenance.append({"path": str(manifest.resolve()), "sha256": sha(raw), "rows": len(source_rows)})
        for row in source_rows:
            row = dict(row)
            for key in ("path", "gold"):
                row[key] = str((manifest.parent / row[key]).resolve())
                if not Path(row[key]).is_file():
                    raise ValueError("missing private source")
            primary, presence, basis = labeled(row)
            row.update(partition=partition, page_type=primary, presence=presence, label_basis=basis)
            if not row.get("sha256"):
                raise ValueError("source lacks frozen content identity")
            if sha(Path(row["path"]).read_bytes()) != row["sha256"]:
                raise ValueError("source HTML hash mismatch")
            if not row.get("registrable_domain"):
                excluded_unknown_domain += 1
                continue
            rows.append(row)
    return rows, provenance, excluded_unknown_domain


def freeze(cache, daniel, output):
    sources = [cache / d for d in SOURCE_DIRS] + [daniel]
    dev, dev_src, dev_excluded = make_view([d/"dev.json" for d in sources], "dev")
    val, val_src, val_excluded = make_view([d/"validation.json" for d in sources], "validation")
    for key in ("registrable_domain", "sha256"):
        if {r[key] for r in dev} & {r[key] for r in val}:
            raise ValueError("cross-partition frozen identity")
    old = os.umask(0o077)
    try:
        output.mkdir(mode=0o700, parents=True, exist_ok=False)
        report = {}
        for split, rows, source, excluded in (("dev", dev, dev_src, dev_excluded), ("validation", val, val_src, val_excluded)):
            raw = json.dumps(rows, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode()
            (output / (split + ".json")).write_bytes(raw)
            report[split] = {"sha256": sha(raw), "rows": len(rows),
                             "domains": len({r["registrable_domain"] for r in rows}),
                             "excluded_unknown_domain": excluded,
                             "primary_counts": dict(Counter(r["page_type"] or "unknown" for r in rows)),
                             "source_manifests": source}
        (output/"view-report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
        return {k: {a:b for a,b in v.items() if a != "source_manifests"} for k,v in report.items()}
    finally:
        os.umask(old)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("cache", type=Path)
    p.add_argument("daniel", type=Path)
    p.add_argument("output", type=Path)
    a = p.parse_args()
    if a.output.resolve().is_relative_to(Path(__file__).resolve().parents[2]):
        p.error("private output must be outside repository")
    print(json.dumps(freeze(a.cache, a.daniel, a.output), indent=2))


if __name__ == "__main__":
    main()
