"""Source-only ownership scoring extensions; previous campaign scorer retained.

Explicit plain-text alternate controls are inert text, not HTML. Graph metrics
score graph-native bodies/metadata/topology separately from rendered replies.
"""
from collections import Counter
from compare_corpus import words, score
from evaluate_partial_replies import norm, match_replies
from evaluate_ownership_evidence import metrics as previous_metrics
from evaluate_ownership_evidence import payload_text as html_payload_text


def format_of(a):
    """Respect explicit format and the legacy production projection contract."""
    v = a.get('payloadFormat')
    if v is not None:
        return v if v in ('htmlFragment', 'plainText') else None
    # Old structured articleBody projected as plain iff there was no '<'.
    if a.get('kind') == 'structuredNewsBody' and '<' not in a.get('payload', ''):
        return 'plainText'
    return 'htmlFragment'


def payload_text(payload, fmt):
    if fmt == 'plainText':
        return norm(payload)
    if fmt == 'htmlFragment':
        return html_payload_text(payload)
    raise ValueError('unknown alternate payload format')


def checked_residual(a):
    """Validate UTF-8 spans and exact complement; normalize by declared format."""
    fmt = format_of(a)
    if fmt is None or not isinstance(a.get('payload'), str):
        return None
    raw = a['payload'].encode('utf-8')
    matched, last = [], 0
    for span in a.get('paragraphSpans', []):
        begin, end = span.get('begin'), span.get('end')
        if type(begin) is not int or type(end) is not int or not last <= begin < end <= len(raw):
            return None
        try:
            raw[begin:end].decode('utf-8')
        except UnicodeDecodeError:
            return None
        if span.get('witnessNode') is not None:
            if type(span['witnessNode']) is not int or span['witnessNode'] < 0:
                return None
            matched.append((begin, end))
        last = end
    wanted, cursor = [], 0
    for begin, end in matched:
        if cursor < begin:
            wanted.append((cursor, begin))
        cursor = end
    if cursor < len(raw):
        wanted.append((cursor, len(raw)))
    actual = []
    for span in a.get('uncorroboratedRanges', []):
        begin, end = span.get('begin'), span.get('end')
        if type(begin) is not int or type(end) is not int:
            return None
        actual.append((begin, end))
    if actual != wanted:
        return None
    try:
        return norm(' '.join(payload_text(raw[b:e].decode('utf-8'), fmt) for b, e in wanted))
    except UnicodeDecodeError:
        return None


def known_corroborated_chunks(g):
    # A missing representation has no scored residual precision. The
    # source-only denominator remains visible even when no candidate emits.
    source = Counter(norm(t) for t in g.get('source_text', '').split('\n\n') if norm(t))
    expected = Counter(norm(t) for t in g.get('residual_paragraphs', []) if norm(t))
    return source - expected


def alternate_metrics(case, docs):
    out = Counter()
    if 'alternate_representations' not in case:
        return out  # unlabeled is not a hard negative
    gold = case['alternate_representations']
    alt_sections = [d.get('alternate-representations:v1', {}) for d in docs]
    actual = [v for section in alt_sections for v in section.get('representations', [])]
    for section in alt_sections:
        route = section.get('routing')
        if route is None:
            continue
        out['alternate_protected_routes'] += 1
        valid = type(route.get('replacementOwnerRoot')) is int and route['replacementOwnerRoot'] >= 0 and any(
            a.get('sourceNode') == route.get('excludedControl') and
            a.get('sourceArticleRoot') == route['replacementOwnerRoot']
            for a in section.get('representations', []))
        out['alternate_invalid_protected_routes'] += not valid
    out['alternate_labeled_pages'] = 1
    out['alternate_expected'] = len(gold)
    out['alternate_emitted'] = len(actual)
    out['alternate_format_known'] = sum(g.get('payload_format') in ('htmlFragment', 'plainText') for g in gold)
    out['alternate_residual_expected'] = sum(len(g.get('residual_paragraphs', [])) for g in gold)
    out['alternate_known_corroborated_expected'] = sum(sum(known_corroborated_chunks(g).values()) for g in gold)
    edges = []
    kinds = {'republish-control': 'republishControl', 'structured-news-body': 'structuredNewsBody',
             'structured-articleBody': 'structuredNewsBody'}
    for i, g in enumerate(gold):
        for j, a in enumerate(actual):
            if kinds.get(g['kind']) != a.get('kind') or not isinstance(a.get('payload'), str):
                continue
            fmt = format_of(a)
            raw = a['payload']
            exact = 'source_payload' in g and g['source_payload'] == raw
            text_exact = fmt is not None and bool(g.get('source_text')) and norm(g['source_text']) == payload_text(raw, fmt)
            if exact or text_exact:
                fmt_match = g.get('payload_format') == fmt
                edges.append((not exact, not text_exact, not fmt_match, i, j))
    used_gold, used_actual = set(), set()
    for neq_payload, neq_text, neq_format, i, j in sorted(edges):
        if i in used_gold or j in used_actual:
            continue
        used_gold.add(i)
        used_actual.add(j)
        out['alternate_corresponding'] += 1
        out['alternate_payload_exact'] += not neq_payload
        out['alternate_text_exact'] += not neq_text
        a, g = actual[j], gold[i]
        known = g.get('payload_format') in ('htmlFragment', 'plainText')
        out['alternate_format_exact'] += known and not neq_format
        out['alternate_format_wrong'] += known and neq_format
        residual = checked_residual(a)
        out['alternate_invalid_ranges'] += residual is None
        # Wrong format is not independently valid source residual.
        if residual is None or (known and neq_format):
            continue
        expected_residual = [norm(t) for t in g.get('residual_paragraphs', []) if norm(t)]
        actual_hits = Counter()
        for marker in expected_residual:
            if actual_hits[marker] < residual.count(marker):
                actual_hits[marker] += 1
        out['alternate_residual_exact'] += sum(actual_hits.values())
        corroborated = known_corroborated_chunks(g)
        out['alternate_known_corroborated_scored'] += sum(corroborated.values())
        for marker, count in corroborated.items():
            out['alternate_false_known_residuals'] += min(count, residual.count(marker))
    out['alternate_unmatched_emitted'] = len(actual) - len(used_actual)
    return out


def graph_field(a, key):
    field = a.get(key)
    value = field.get('value') if isinstance(field, dict) else None
    return value if isinstance(value, str) and value.strip() else None


def graph_metrics(case, docs):
    """Structured graph body/authority metrics; never use metadata to match posts."""
    out = Counter()
    expected = [r for d in case.get('documents', []) if d['type'] == 'discussion' for r in d.get('replies', [])]
    if case.get('discussion_scope') != 'complete-visible-capture':
        return out  # no graph FP claims where not independently labeled
    graphs = [d['discussion-graph:v1'] for d in docs if 'discussion-graph:v1' in d]
    actual = []
    for thread, graph in enumerate(graphs):
        vertices = graph.get('vertices', [])
        seen, valid = set(), True
        for i, v in enumerate(vertices):
            source = v.get('sourceRoot')
            parent = v.get('parentOrdinal')
            evidence = v.get('parentEvidence')
            if (type(source) is not int or source < 0 or source in seen or
                    (i and type(vertices[i - 1].get('sourceRoot')) is int and source <= vertices[i - 1]['sourceRoot']) or
                    ((parent is None) != (evidence == 'unknown')) or
                    (parent is not None and (type(parent) is not int or not 0 <= parent < i))):
                out['graph_invalid_topology'] += 1
                valid = False
            seen.add(source)
        out['graph_invalid_threads'] += not valid
        for i, v in enumerate(vertices):
            actual.append({**v, '_id': (thread, i), '_parent': None if v.get('parentOrdinal') is None else (thread, v['parentOrdinal']),
                           '_valid_topology': valid,
                           'text': v.get('explicitBody') or v.get('body') or ''})
    out['graph_vertices'] = len(actual)
    out['graph_vertices_expected'] = len(expected)
    matched = match_replies(expected, actual)
    strong = {i: v for i, v in matched.items() if v[2] or v[1] >= .5}
    ids = {expected[i]['id']: actual[v[0]]['_id'] for i, v in strong.items() if actual[v[0]]['_valid_topology']}
    out['graph_body_corresponding'] = len(strong)
    out['graph_exact_body'] = sum(v[2] for v in strong.values())
    out['graph_unmatched_vertices'] = len(actual) - len(strong)
    ordered = [v[0] for _, v in sorted(strong.items())]
    out['graph_order_inversions'] = sum(a >= b for i, a in enumerate(ordered) for b in ordered[i + 1:])
    if expected:
        p, r, f = score(words('\n\n'.join(e['text'] for e in expected)), '\n\n'.join(v['text'] for v in actual))
        out.update(graph_body_pages=1, graph_body_precision_sum=p, graph_body_recall_sum=r, graph_body_macro_f1_sum=f)
    for i, e in enumerate(expected):
        a = actual[strong[i][0]] if i in strong else {}
        if a:
            out['graph_legacy_body_exact'] += norm(a.get('body')) == norm(e['text'])
            out['graph_explicit_body_exact'] += bool(a.get('explicitBody')) and norm(a['explicitBody']) == norm(e['text'])
        if e.get('parent_known'):
            out['graph_parent_known'] += 1
            parent = e.get('parent_id')
            exact = bool(a.get('_valid_topology')) and (parent is None or parent in ids) and a.get('_parent') == (None if parent is None else ids[parent])
            out['graph_parent_exact'] += exact
            out['graph_parent_wrong_present'] += bool(a and a.get('_parent') is not None) and not exact
        for gold_key, name in (('author', 'author'), ('timestamp', 'posted'), ('modified_timestamp', 'modified')):
            value = e.get(gold_key)
            known = bool(value) and (e.get(gold_key + '_known', name == 'modified'))
            observed = graph_field(a, name)
            if known:
                out[f'graph_{name}_known'] += 1
                exact = bool(a) and norm(value) == norm(observed)
                out[f'graph_{name}_exact'] += exact
                out[f'graph_{name}_wrong'] += bool(observed) and not exact
            elif e.get(gold_key + '_explicitly_absent'):
                out[f'graph_{name}_explicit_absent'] += 1
                out[f'graph_{name}_false_attribution'] += bool(observed)
    for name in ('author', 'posted', 'modified'):
        out[f'graph_{name}_present'] = sum(bool(graph_field(a, name)) for a in actual)
    return out


def metrics(case, row, root=None):
    # Reuse reviewed editorial region one-to-one scoring. Alternate and graph
    # changes are independent additive channels, with strict label presence.
    stripped_case = {k: v for k, v in case.items() if k != 'alternate_representations'}
    stripped_row = {**row, 'documents': [{k: v for k, v in d.items() if k != 'discussion-graph:v1'} for d in row.get('documents', [])]}
    out = previous_metrics(stripped_case, stripped_row, root)
    for key in list(out):
        if key.startswith('graph_'):
            del out[key]
    out.update(alternate_metrics(case, row.get('documents', [])))
    out.update(graph_metrics(case, row.get('documents', [])))
    return out
