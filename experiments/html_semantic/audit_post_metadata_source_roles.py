#!/usr/bin/env python3
"""Development-only explicit source role correspondence, independent of native selection.

Derive conservative literal labels from DOM/JSON declarations before invoking
either native executable. This is a source-evidence diagnostic, not a fresh
held-out gold corpus; output only counts and immutable hashes.
"""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path

from lxml import etree, html

from evaluate_post_metadata import native
from evaluate_parallel_metadata import literal

SCHEMA_CONTEXTS = {
    base + suffix
    for base in ('http://schema.org', 'https://schema.org',
                 'http://www.schema.org', 'https://www.schema.org')
    for suffix in ('', '/')
}
ARTICLES = {
    'Article', 'NewsArticle', 'Report', 'BlogPosting', 'TechArticle',
    'LiveBlogPosting', 'ScholarlyArticle', 'AnalysisNewsArticle',
    'ReportageNewsArticle', 'OpinionNewsArticle', 'BackgroundNewsArticle',
}
ACTORS = {'Person', 'Organization', 'NewsMediaOrganization'}


def simple_context(value):
    """Only literal schema context or omission; abstain on object/array maps."""
    if not isinstance(value, dict):
        return False
    c = value.get('@context')
    return '@context' not in value or isinstance(c, str) and c in SCHEMA_CONTEXTS


def entries(root):
    if isinstance(root, list):
        return root
    if not isinstance(root, dict) or not simple_context(root):
        return []
    graph = root.get('@graph')
    if isinstance(graph, list) and root.get('@type') in (None, 'WebPage'):
        return graph
    return [root]


def display_literal(raw):
    value = literal(raw)
    if not value or value.startswith(('/', '#')) or '://' in value:
        return ''
    if value.lower().startswith(('mailto:', 'urn:', 'tel:', 'http:', 'https:')):
        return ''
    return value


def explicit_labels(raw):
    try:
        document = html.fromstring(raw)
    except (ValueError, TypeError, etree.LxmlError):
        return {}
    labels = {}
    tags = [
        n for n in document.xpath('//head/meta')
        if (n.get('name') or n.get('property') or '').lower() in ('dc.publisher', 'dcterms.publisher')
        and not n.get('http-equiv') and not n.get('itemprop') and n.get('itemscope') is None
        and not (n.get('name') and n.get('property') and n.get('property').lower() not in ('dc.publisher', 'dcterms.publisher'))
    ]
    if tags:
        values = {display_literal(n.get('content')) for n in tags}
        if all(not literal(n.get('content')) for n in tags):
            labels['dc_publisher_empty'] = ''
        elif len(values) == 1 and next(iter(values)):
            labels['dc_publisher'] = next(iter(values))
    blocks = []
    total_bytes = 0
    for node in document.xpath('//head/script[@type="application/ld+json"]'):
        text = node.text or ''
        if not text:
            continue
        total_bytes += len(text.encode())
        if total_bytes > 128 * 1024:
            return labels
        try:
            root = json.loads(text)
        except (ValueError, TypeError):
            return labels
        block = [e for e in entries(root) if isinstance(e, dict) and simple_context(e)]
        blocks.append(block)
    articles = [
        (bi, e) for bi, block in enumerate(blocks) for e in block
        if isinstance(e.get('@type'), str) and e['@type'] in ARTICLES
    ]
    if len(articles) != 1:
        return labels
    bi, article = articles[0]
    for role in ('publisher', 'author'):
        ref = article.get(role)
        if not isinstance(ref, dict) or not simple_context(ref) or ref.get('name'):
            continue
        id_ = ref.get('@id')
        if not isinstance(id_, str) or not id_:
            continue
        if any(e.get('@id') == id_ and e.get('name') for e in blocks[bi]):
            continue  # local, not a cross-block missing identity
        matching = [
            e for j, block in enumerate(blocks) if j != bi for e in block
            if e.get('@id') == id_ and e.get('name')
        ]
        if not matching or any(e.get('@type') not in ACTORS or not isinstance(e.get('name'), str)
                               for e in matching):
            continue
        names = {display_literal(e['name']) for e in matching}
        kinds = {('person' if e['@type'] == 'Person' else 'organization') for e in matching}
        ref_type = ref.get('@type')
        if ref_type is not None and ref_type not in ACTORS:
            continue
        if ref_type is not None and kinds != {('person' if ref_type == 'Person' else 'organization')}:
            continue
        if len(names) == 1 and len(kinds) == 1 and next(iter(names)):
            labels['cross_head_' + role] = next(iter(names))
    return labels


def audit(manifest, baseline, candidate, allowed_root):
    path = manifest.parent.resolve()
    raw_manifest = manifest.read_bytes()
    cases = json.loads(raw_manifest)
    if not cases or any((c.get('partition') or c.get('split')) != 'dev' for c in cases):
        raise ValueError('development-only source diagnostic')
    labels = []
    for c in cases:
        source = path / c['path']
        if source.is_symlink() or not source.resolve().is_relative_to(allowed_root):
            raise ValueError('unsafe input path')
        raw = source.read_bytes()
        if hashlib.sha256(raw).hexdigest() != c['sha256']:
            raise ValueError('input hash mismatch')
        labels.append(explicit_labels(raw))
    options = {'source-url-from-record-key': True, 'include-source-identity': True,
               'reconcile-source-evidence': True}
    old = native(baseline, options, cases, path, allowed_root)
    new = native(candidate, {**options, 'reconcile-owned-metadata': True}, cases, path, allowed_root)
    totals = Counter(pages=len(cases))
    for gold, previous, revised in zip(labels, old, new):
        for role, wanted in gold.items():
            field = 'author' if role.endswith('_author') else 'publisher_name'
            a, b = literal(previous.get(field)), literal(revised.get(field))
            totals[role + ':observed'] += 1
            if role == 'dc_publisher_empty':
                totals[role + ':prior_blank'] += not a
                totals[role + ':candidate_blank'] += not b
                totals[role + ':new_value_when_prior_blank'] += not a and bool(b)
            else:
                totals[role + ':prior_exact'] += a == wanted
                totals[role + ':candidate_exact'] += b == wanted
                totals[role + ':candidate_wrong_present'] += bool(b) and b != wanted
    return {
        'manifest_sha256': hashlib.sha256(raw_manifest).hexdigest(),
        'baseline_sha256': hashlib.sha256(Path(baseline).read_bytes()).hexdigest(),
        'candidate_sha256': hashlib.sha256(Path(candidate).read_bytes()).hexdigest(),
        'aggregate': dict(totals),
    }


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('manifest', type=Path)
    p.add_argument('--baseline', required=True, type=Path)
    p.add_argument('--candidate', required=True, type=Path)
    p.add_argument('--historical-root', type=Path)
    args = p.parse_args()
    root = (args.historical_root or args.manifest.parent).resolve()
    try:
        result = audit(args.manifest, args.baseline, args.candidate, root)
    except (ValueError, TypeError, KeyError, OSError):
        raise SystemExit('private source diagnostic failed; no case output') from None
    print(json.dumps(result, sort_keys=True))


if __name__ == '__main__':
    main()
