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
import random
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
        got = row.get(field, "")
        if field == "author" and isinstance(want, list):
            if want and all(isinstance(name, str) and name.strip() for name in want):
                out["author_list_known"] += 1
                out["author_list_emitted"] += bool(got)
                out["author_list_exact"] += got == "; ".join(want)
            continue
        if not isinstance(want, str) or not want.strip():
            continue
        out[field + "_known"] += 1
        out[field + "_emitted"] += bool(got)
        out[field + "_strict_exact"] += got == want
        # HTTP paths, queries and opaque identifiers are case-sensitive;
        # never treat generic text folding as URL identity equivalence.
        if field != "canonical_url":
            out[field + "_text_normalized_exact"] += normalize_text(got) == normalize_text(want)
        if field in DATES:
            normalized = normalized_gold_date(want, case.get("language") or "en")
            out[field + "_semantic_known"] += bool(normalized)
            out[field + "_semantic_exact"] += bool(normalized and got == normalized)
    return out


def run_probe(binary, paths, batch, source_context=False):
    try:
        arguments = [str(binary.resolve())]
        if source_context:
            arguments.append("--record-key-urls")
            for path, case in zip(paths, batch):
                arguments.extend((str(path), case.get("final_url") or case.get("url") or ""))
        else:
            arguments.extend(map(str, paths))
        result = subprocess.run(arguments, capture_output=True, check=True, timeout=120)
        predictions = [json.loads(line) for line in result.stdout.splitlines()]
    except (subprocess.SubprocessError, OSError, ValueError):
        raise RuntimeError("native metadata probe failed") from None
    if len(predictions) != len(batch):
        raise RuntimeError("native metadata probe cardinality mismatch")
    return predictions


def paired_intervals(clusters, repetitions=2000):
    rng = random.Random(20261205)
    answer = {}
    names = set(key for group in clusters.values() for key in group)
    for name in sorted(names):
        groups = [g[name] for g in clusters.values() if name in g and g[name][1]]
        if not groups:
            continue
        delta = sum(g[0] for g in groups)
        denominator = sum(g[1] for g in groups)
        values = []
        if len(groups)>1:
            for _ in range(repetitions):
                sample = rng.choices(groups, k=len(groups))
                values.append(sum(g[0] for g in sample)/sum(g[1] for g in sample))
            values.sort()
        answer[name] = {"changed_correct": delta,"known": denominator,"domains":len(groups),
                        "delta":delta/denominator,
                        "interval95": [values[int(.025*len(values))], values[int(.975*len(values))]] if values else None}
    return answer


def evaluate(manifest, binary, source_context=False, baseline=None):
    try:
        raw = manifest.read_bytes()
        rows = json.loads(raw)
    except (OSError, ValueError):
        raise ValueError("invalid metadata manifest") from None
    digest = hashlib.sha256(raw).hexdigest()
    partitions = {c.get("partition") or c.get("split") for c in rows}
    if not partitions <= {"dev", "validation"} and not (
            partitions == {"heldout"} and digest in LEGACY_VALIDATION):
        raise ValueError("only development and validation manifests are admitted")
    totals = defaultdict(Counter)
    baseline_totals = Counter()
    clusters = defaultdict(dict)
    for start in range(0, len(rows), 64):
        batch = rows[start:start + 64]
        paths = [manifest.parent / c["path"] for c in batch]
        for path, case in zip(paths, batch):
            try:
                actual_digest = hashlib.sha256(path.read_bytes()).hexdigest()
            except OSError:
                raise ValueError("source unavailable") from None
            if not case.get("sha256") or actual_digest != case["sha256"]:
                raise ValueError("source seal mismatch")
        predictions = run_probe(binary, paths, batch, source_context)
        old = run_probe(baseline, paths, batch) if baseline else []
        for index,(case, row) in enumerate(zip(batch, predictions)):
            m = metrics(case, row)
            totals["all"].update(m)
            totals["language:" + (case.get("language") or "unknown")].update(m)
            totals["corpus:" + (case.get("corpus") or case.get("dataset") or "unknown")].update(m)
            if baseline:
                initial = metrics(case, old[index])
                baseline_totals.update(initial)
                domain = case.get("registrable_domain") or "unknown-domain"
                group = clusters[domain]
                for metric, value in m.items():
                    if metric.endswith("_semantic_exact"):
                        denom = metric.removesuffix("_exact") + "_known"
                    elif metric.endswith("_strict_exact"):
                        denom = metric.removesuffix("_strict_exact") + "_known"
                    elif metric.endswith("_text_normalized_exact"):
                        denom = metric.removesuffix("_text_normalized_exact") + "_known"
                    elif metric == "author_list_exact":
                        denom = "author_list_known"
                    else:
                        continue
                    old_delta,old_count = group.get(metric,(0,0))
                    group[metric]=(old_delta+value-initial[metric],old_count+m[denom])
    answer = {"manifest_sha256": digest, "groups": totals}
    if baseline:
        answer["baseline"] = baseline_totals
        answer["paired_domain_cluster"] = paired_intervals(clusters)
    return answer


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("manifest", type=Path)
    p.add_argument("binary", type=Path)
    p.add_argument("--record-key-urls", action="store_true", help="explicit trusted capture URL context")
    p.add_argument("--paired-baseline", type=Path, help="same-input baseline native probe")
    a = p.parse_args()
    print(json.dumps(evaluate(a.manifest, a.binary, a.record_key_urls, a.paired_baseline), sort_keys=True))


if __name__ == "__main__":
    main()
