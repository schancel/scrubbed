#!/usr/bin/env python3
"""Development-only audit of gold-correlated explicit metadata, no raw output.

Independent lxml parser; evidence coverage is conditional on the supported
source shapes below, not an exhaustive annotation of every explicit field.
"""
import argparse
from collections import Counter, defaultdict
from datetime import datetime
import hashlib
import json
from pathlib import Path
import re

from lxml import etree, html

from compare_corpus import probe
from evaluate_locale_dates import gold_date
from evaluate_metadata import normalized

FIELDS = ("title", "author", "publish_date")
ARTICLE_TYPES = frozenset(("Article", "NewsArticle", "BlogPosting", "LiveBlogPosting",
                           "TechArticle", "ScholarlyArticle", "AnalysisNewsArticle",
                           "AskPublicNewsArticle", "BackgroundNewsArticle", "OpinionNewsArticle",
                           "ReportageNewsArticle", "ReviewNewsArticle", "SatiricalArticle",
                           "Report", "MedicalScholarlyArticle", "AdvertiserContentArticle"))
MAX_JSON_BYTES = 256 * 1024
ISO = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}(?:[T ][0-9]{2}:[0-9]{2}(?::[0-9]{2}(?:\.[0-9]+)?)?(?:Z|[+-][0-9]{2}:?[0-9]{2})?)?")


def iso_date(value):
    """Validate explicit date or datetime; preserve its written calendar date."""
    if not isinstance(value, str):
        return None
    value = value.strip()
    if not ISO.fullmatch(value):
        return None
    offset = re.search(r"[+-]([0-9]{2}):?([0-9]{2})$", value[10:])
    if offset and (int(offset[1]) > 23 or int(offset[2]) > 59):
        return None
    try:
        return datetime.fromisoformat(value.replace("Z", "+00:00")).date().isoformat()
    except ValueError:
        return None


def norm(field, raw):
    if not isinstance(raw, str):
        return None
    if field == "publish_date":
        return iso_date(raw)
    value = normalized(raw)
    if not value or (field == "author" and re.match(r"^(?:https?://|mailto:)", value)):
        return None
    return value


def types(obj):
    t = obj.get("@type", [])
    return {t} if isinstance(t, str) else {x for x in t if isinstance(x, str)} if isinstance(t, list) else set()


def entries(root):
    """Top-level object/array/graph only; don't treat arbitrary nested stories as page."""
    if isinstance(root, list):
        return [x for x in root if isinstance(x, dict)]
    if isinstance(root, dict):
        graph = root.get("@graph")
        return [root] + ([x for x in graph if isinstance(x, dict)] if isinstance(graph, list) else [])
    return []


def author_value(raw, identities):
    if isinstance(raw, list):
        parts = [author_value(x, identities) if not isinstance(x, list) else None for x in raw]
        return "; ".join(parts) if parts and all(parts) else None
    if isinstance(raw, str):
        return norm("author", raw)
    if not isinstance(raw, dict) or (types(raw) and not types(raw) & {"Person", "Organization"}):
        return None
    if isinstance(raw.get("name"), str):
        return norm("author", raw["name"])
    key = raw.get("@id")
    names = identities.get(key, set()) if isinstance(key, str) else set()
    return next(iter(names)) if len(names) == 1 else None


def collect(raw):
    """Map field to sets of values per independent evidence channel."""
    tree = html.fromstring(raw, parser=html.HTMLParser(encoding="UTF-8", no_network=True))
    evidence = {f: defaultdict(set) for f in FIELDS}

    def offer(field, channel, value):
        v = norm(field, value)
        if v:
            evidence[field][channel].add(v)

    for node in tree.xpath("//head/title"):
        offer("title", "browser-title", node.text_content())
    for node in tree.xpath("//head/meta[@content]"):
        v = node.get("content")
        for prop in (node.get("name", ""), node.get("property", "")):
            prop = prop.lower()
            if prop in ("og:title", "twitter:title"):
                offer("title", prop, v)
            elif prop in ("author", "article:author"):
                offer("author", prop, v)
            elif prop == "article:published_time":
                offer("publish_date", prop, v)
        if "itemscope" not in node.attrib and "datePublished" in node.get("itemprop", "").split():
            offer("publish_date", "head-itemprop", v)
    budget = 0
    for node in tree.xpath("//script[@type='application/ld+json']"):
        source = node.text or ""
        size = len(source.encode("utf-8"))
        if budget + size > MAX_JSON_BYTES:
            continue
        budget += size
        try:
            candidates = entries(json.loads(source))
        except (ValueError, RecursionError):
            continue
        identities = defaultdict(set)
        for entry in candidates:
            key, name = entry.get("@id"), norm("author", entry.get("name"))
            if isinstance(key, str) and name and types(entry) & {"Person", "Organization"}:
                identities[key].add(name)
        for entry in candidates:
            if not types(entry) & ARTICLE_TYPES:
                continue
            offer("title", "typed-ldjson", entry.get("headline"))
            offer("publish_date", "typed-ldjson", entry.get("datePublished"))
            offer("author", "typed-ldjson", author_value(entry.get("author"), identities))
    return evidence


def expected(field, metadata, lang):
    raw = metadata.get(field)
    if field == "publish_date":
        return iso_date(raw) or gold_date(raw, lang)[0]
    return norm(field, raw)


def audit(manifest, binaries):
    contents = manifest.read_bytes()
    cases = json.loads(contents)
    if not cases or any(c["split"] != "dev" for c in cases):
        raise ValueError("development-only manifest required")
    if len(binaries) != 2:
        raise ValueError("exactly two metadata probes required")
    root = manifest.resolve().parent
    counts = {f: Counter() for f in FIELDS}
    parse_failed = 0
    for start in range(0, len(cases), 32):
        batch = cases[start:start+32]
        paths = [root / c["path"] for c in batch]
        results = [probe([str(binary.resolve())], paths)[0] for binary in binaries]
        for j, (case, path) in enumerate(zip(batch, paths)):
            try:
                evidence = collect(path.read_bytes())
            except (etree.LxmlError, UnicodeError, ValueError):
                parse_failed += 1
                evidence = {f: {} for f in FIELDS}
            for field in FIELDS:
                out = counts[field]
                wanted = expected(field, case.get("metadata", {}), case.get("language", "en"))
                if not wanted:
                    out["noncomparable"] += 1
                    continue
                out["comparable"] += 1
                channels = evidence[field]
                values = set().union(*channels.values()) if channels else set()
                matched = wanted in values
                if values:
                    out["explicit_values_present"] += 1
                if not matched:
                    continue
                categories = ["matching_evidence"]
                categories.append("matching_conflict" if values != {wanted} else "matching_unconflicted")
                if sum(wanted in v for v in channels.values()) >= 2:
                    categories.append("matching_multi_channel")
                for category in categories:
                    out[category] += 1
                    for name, rows in zip(("initial", "current"), results):
                        actual = norm(field, rows[j].get(field))
                        out[f"{name}_{category}_present"] += bool(actual)
                        out[f"{name}_{category}_exact"] += actual == wanted
    yield {"group": "audit", "manifest_sha256": hashlib.sha256(contents).hexdigest(),
           "pages": len(cases), "independent_parse_failed": parse_failed,
           "evidence_scope": "gold-correlated head title/OGP/Twitter/author/published and top-level editorial JSON-LD"}
    for field, stats in counts.items():
        yield {"group": field, **stats}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("manifest", type=Path)
    p.add_argument("initial", type=Path)
    p.add_argument("current", type=Path)
    a = p.parse_args()
    for row in audit(a.manifest, [a.initial, a.current]):
        print(json.dumps(row))


if __name__ == "__main__":
    main()
