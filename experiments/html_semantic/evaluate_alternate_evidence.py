"""Aggregate-only evaluation against source-annotated dev/blinded-validation.

Run the native evidence probe privately and emit only aggregate counts. This
helper refuses final partitions; the coordinator's separate sealed evaluator
owns the final admission. Source comparison is explicit text equality, never
record count overlap.
"""
import argparse
import collections
import hashlib
import json
from pathlib import Path
import subprocess

import lxml.html


def norm(text):
    return " ".join(text.split())


def visible_payload(raw):
    try:
        node = lxml.html.fragment_fromstring(raw, create_parent=True)
    except (ValueError, lxml.etree.ParserError):
        return ""
    for child in node.xpath(".//script|.//style|.//template"):
        child.drop_tree()
    return norm(" ".join(node.itertext()))


def uncorroborated(record):
    raw = record["payload"].encode("utf-8")
    ranges = record.get("uncorroboratedRanges", [{"begin": 0, "end": len(raw)}])
    previous = 0
    values = []
    for span in ranges:
        start, end = span["begin"], span["end"]
        if not previous <= start < end <= len(raw):
            raise ValueError("malformed alternate range")
        values.append(raw[start:end])
        previous = end
    return b"".join(values).decode("utf-8")


def evaluate(manifest, probe):
    root = manifest.parent
    rows = json.loads(manifest.read_text())
    if not rows or any(row.get("partition") not in ("dev", "development", "validation", "val")
                       for row in rows):
        raise ValueError("alternate diagnostic accepts only dev/validation cohorts")
    inputs = [root / row["path"] for row in rows]
    for row, source in zip(rows, inputs):
        if hashlib.sha256(source.read_bytes()).hexdigest() != row["sha256"]:
            raise ValueError("input integrity mismatch")
    try:
        native = subprocess.run([str(probe), *map(str, inputs)], capture_output=True, check=True, timeout=180)
        observations = [json.loads(line) for line in native.stdout.splitlines()]
    except (subprocess.SubprocessError, OSError, ValueError):
        raise RuntimeError("private alternate diagnostic failed") from None
    if len(observations) != len(rows):
        raise ValueError("wrong native row count")
    counts = collections.Counter()
    by_family = collections.defaultdict(collections.Counter)
    for row, obs in zip(rows, observations):
        family = row.get("publisher_family", "unknown")
        current = collections.Counter(documents=1)
        gold = row.get("alternate_representations")
        if gold is None:  # unknown label, not negative
            current["unlabelled"] += 1
            counts.update(current)
            by_family[family].update(current)
            continue
        if obs.get("status"):
            current["abstained"] += 1
        records = obs.get("representations", [])
        current["expected"] += len(gold)
        current["records"] += len(records)
        used = set()
        for expected in gold:
            wanted = {"republish-control": "republishControl",
                      "structured-news-body": "structuredNewsBody"}.get(expected["kind"])
            known = norm(expected.get("source_text", ""))
            residuals = [norm(x) for x in expected.get("residual_paragraphs", [])]
            current["expected_residuals"] += len(residuals)
            candidates = [(i, rec) for i, rec in enumerate(records)
                          if i not in used and rec["kind"] == wanted]
            exact = [(i, rec) for i, rec in candidates
                     if known and known == visible_payload(rec["payload"])]
            if not exact:
                continue  # no identity from kind/count alone
            i, rec = exact[0]
            used.add(i)
            current["source_text_exact"] += 1
            current["residuals_in_payload"] += sum(x in known for x in residuals)
            unmatched = visible_payload(uncorroborated(rec))
            current["residuals_in_uncorroborated"] += sum(x in unmatched for x in residuals)
            current["matched_paragraph_spans"] += sum(s["witnessNode"] is not None for s in rec["paragraphSpans"])
            current["paragraph_spans"] += len(rec["paragraphSpans"])
            current["opaque_payloads"] += bool(rec["projectionIncomplete"])
            current["payload_bytes"] += len(rec["payload"].encode("utf-8"))
            current["uncorroborated_bytes"] += len(uncorroborated(rec).encode("utf-8"))
            current["relation_" + rec["relation"]] += 1
        current["unaligned_records"] += len(records) - len(used)
        counts.update(current)
        by_family[family].update(current)
    # Family labels may be source-specific and private, so emit only
    # anonymized ordinal strata instead of names/URLs.
    return {"counts": dict(counts), "family_strata": [dict(v) for _, v in sorted(by_family.items())],
            "family_count": len(by_family)}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("probe", type=Path)
    args = parser.parse_args()
    print(json.dumps(evaluate(args.manifest, args.probe), sort_keys=True))
