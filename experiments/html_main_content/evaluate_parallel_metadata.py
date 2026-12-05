#!/usr/bin/env python3
"""Evaluate explicitly labeled HTML metadata on a supplied dev/validation corpus.

No source text, paths, entity values, or per-record reports are emitted. Date
normalization applies only to gold labels with a supported explicit Gregorian
shape. The reported denominator excludes unknown/unsupported normalized dates.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
from datetime import date
import re
import json
from pathlib import Path
import subprocess
import unicodedata
from evaluate_locale_dates import gold_date, normalized_label

FIELDS = ("title", "author", "publish_date", "modified_date", "canonical_url", "site_name", "publisher_name", "declared_language", "description")
DATES = ("publish_date", "modified_date")
# Historical validation files predate the explicit validation partition tag.
# Only these exact known manifests may use the older "heldout" label here.
LEGACY_VALIDATION = {
    "07436b7fd3c39bfa0afa8cb3bbc26cc6d8eb716a97a4eecab3da1cddcd0086b2",
    "b9fb30af92d7f67cc41e1e0941da59dc68d3350fdc2a44a60d79b7f897514b2b",
    "4e96bccf4cf9ab7c982a280714e64baa8c532cd214e461bdad63c4b92b830c03",
    "a896627f65c578e89200010a2db1acab0b92a31e1e41ef56c98d43cb162f505f",
    "0a92b66947b32e026b985de150be5cde05a73b06d4f8c74ee0debc966882d406",
}


def normalize_text(value):
    return " ".join(unicodedata.normalize("NFC", value or "").casefold().split())


# Gold can be a complete explicit ISO-like timestamp, not just the already
# day-normalized locale labels handled by the historical scorer. Validate the
# entire date/time/offset, then preserve the written calendar day. Never
# timezone-shift it or discard arbitrary trailing content.
ISO_GOLD = re.compile(r"(?P<day>[0-9]{4}-[0-9]{2}-[0-9]{2})(?:[T ]"
                      r"(?P<h>[0-9]{2}):(?P<m>[0-9]{2})(?::(?P<s>[0-9]{2})(?:\.[0-9]+)?)?"
                      r"(?: ?(?:Z|(?P<sign>[+-])(?P<zh>[0-9]{2}):?(?P<zm>[0-9]{2})))?)?")
ZH_GOLD = re.compile(r"(?:(?:发布时间|發佈時間|发布日期|發表時間)[：:] ?)?"
                     r"([0-9]{4})年([0-9]{1,2})月([0-9]{1,2})日"
                     r"(?: ([0-9]{1,2}):([0-9]{2})(?::([0-9]{2}))?)?")


def normalized_gold_date(value, lang):
    match = ISO_GOLD.fullmatch(value.strip())
    if match:
        try:
            day = date.fromisoformat(match["day"])
            checks = (("h",23),("m",59),("s",59),("zh",23),("zm",59))
            if any(match[key] is not None and int(match[key]) > bound for key,bound in checks):
                return None
            return day.isoformat()
        except ValueError:
            return None
    if lang.lower().split("-")[0] == "zh":
        match = ZH_GOLD.fullmatch(normalized_label(value))
        if match:
            y,m,d,h,minute,sec = match.groups()
            try:
                if any(x is not None and int(x)>lim for x,lim in ((h,23),(minute,59),(sec,59))):
                    return None
                return date(int(y),int(m),int(d)).isoformat()
            except ValueError:
                return None
    return gold_date(value, lang)[0]


def metrics(case, row):
    out = Counter(pages=1, parse_ok=int(row.get("parse") == "ok"))
    for field in FIELDS:
        metadata = case.get("metadata", {})
        want = metadata.get(field)
        if field == "declared_language" and want is None:
            want = metadata.get("language")
        if field == "publisher_name" and want is None:
            want = metadata.get("publisher")
        if not isinstance(want, str) or not want.strip():
            continue
        got = row.get(field, "")
        out[field + "_known"] += 1
        out[field + "_emitted"] += bool(got)
        out[field + "_strict_exact"] += got == want
        out[field + "_text_normalized_exact"] += normalize_text(got) == normalize_text(want)
        if field in DATES:
            normalized = normalized_gold_date(want, case.get("language") or "en")
            out[field + "_semantic_known"] += bool(normalized)
            out[field + "_semantic_exact"] += bool(normalized and got == normalized)
    return out


def evaluate(manifest, binary):
    raw = manifest.read_bytes()
    rows = json.loads(raw)
    digest = hashlib.sha256(raw).hexdigest()
    partitions = {c.get("partition") or c.get("split") for c in rows}
    if not partitions <= {"dev", "validation"} and not (
            partitions == {"heldout"} and digest in LEGACY_VALIDATION):
        raise ValueError("only development and validation manifests are admitted")
    totals = defaultdict(Counter)
    for start in range(0, len(rows), 64):
        batch = rows[start:start + 64]
        paths = [manifest.parent / c["path"] for c in batch]
        for path, case in zip(paths, batch):
            if not case.get("sha256") or hashlib.sha256(path.read_bytes()).hexdigest() != case["sha256"]:
                raise ValueError("source seal mismatch")
        try:
            result = subprocess.run([str(binary.resolve()), *map(str, paths)], capture_output=True,
                                    check=True, timeout=120)
            predictions = [json.loads(line) for line in result.stdout.splitlines()]
        except (subprocess.SubprocessError, ValueError):
            raise RuntimeError("native metadata probe failed") from None
        if len(predictions) != len(batch):
            raise RuntimeError("native metadata probe cardinality mismatch")
        for case, row in zip(batch, predictions):
            m = metrics(case, row)
            totals["all"].update(m)
            totals["language:" + (case.get("language") or "unknown")].update(m)
            totals["corpus:" + (case.get("corpus") or case.get("dataset") or "unknown")].update(m)
    return {"manifest_sha256": digest, "groups": totals}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("manifest", type=Path)
    p.add_argument("binary", type=Path)
    a = p.parse_args()
    print(json.dumps(evaluate(a.manifest, a.binary), sort_keys=True))


if __name__ == "__main__":
    main()
