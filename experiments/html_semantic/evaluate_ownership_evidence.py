"""Independent evidence scoring; never promote alternate payload into body gold."""
from collections import Counter
from lxml import html
from evaluate_partial_replies import norm, match_replies
from evaluate_general_pages import visible_markdown
from compare_corpus import words, score


def payload_text(payload):
    try:
        fragment = html.fragment_fromstring(payload, create_parent=True)
        for node in fragment.xpath('.//script|.//style|.//template'):
            node.drop_tree()
        return norm(' '.join(fragment.itertext()))
    except (ValueError, html.etree.ParserError):
        return norm(payload)


def metrics(case, row):
    out = Counter(pages=1)
    docs = row.get('documents', [])
    if 'alternate_representations' in case:
        gold = case['alternate_representations']
        actual = [v for d in docs for v in
                  d.get('alternate-representations:v1', {}).get('representations', [])]
        out['alternate_expected'] = len(gold)
        out['alternate_emitted'] = len(actual)
        out['alternate_residual_expected'] = sum(len(g.get('residual_paragraphs', [])) for g in gold)
        edges = []
        kinds = {'republish-control': 'republishControl', 'structured-news-body': 'structuredNewsBody'}
        for i, g in enumerate(gold):
            for j, a in enumerate(actual):
                if kinds.get(g['kind']) != a.get('kind'):
                    continue
                payload = a.get('payload', '')
                exact = 'source_payload' in g and g['source_payload'] == payload
                text_exact = bool(g.get('source_text')) and norm(g['source_text']) == payload_text(payload)
                if exact or text_exact:
                    edges.append((not exact, not text_exact, i, j))
        used_gold, used_actual = set(), set()
        for neq_payload, neq_text, i, j in sorted(edges):
            if i in used_gold or j in used_actual:
                continue
            used_gold.add(i); used_actual.add(j)
            out['alternate_corresponding'] += 1
            out['alternate_payload_exact'] += not neq_payload
            out['alternate_text_exact'] += not neq_text
            a, g = actual[j], gold[i]
            raw = a['payload'].encode('utf-8')
            ranges = a.get('uncorroboratedRanges', [])
            valid, last, parts = True, 0, []
            for span in ranges:
                begin, end = span.get('begin'), span.get('end')
                if not isinstance(begin, int) or not isinstance(end, int) or not last <= begin < end <= len(raw):
                    valid = False
                    break
                try:
                    parts.append(payload_text(raw[begin:end].decode('utf-8')))
                except UnicodeDecodeError:
                    valid = False
                    break
                last = end
            out['alternate_invalid_ranges'] += not valid
            residual = norm(' '.join(parts)) if valid else ''
            out['alternate_residual_exact'] += sum(bool(norm(t)) and norm(t) in residual for t in g.get('residual_paragraphs', []))
        out['alternate_unmatched_emitted'] = len(actual)-len(used_actual)
    for region in case.get('ownership_regions', []):
        if region['role'] != 'editorial':
            continue
        candidates = [d for d in docs if d['type'] == 'article']
        text = norm(' '.join(visible_markdown(d.get('text', '')) for d in candidates))
        out['editorial_regions_expected'] += 1
        out['editorial_regions_emitted'] += bool(candidates)
        for b in region.get('blocks', []):
            if norm(b):
                out['editorial_blocks_expected'] += 1
                out['editorial_blocks_exact'] += norm(b) in text
    expected = [r for d in case.get('documents', []) if d['type'] == 'discussion' for r in d.get('replies', [])]
    graphs = [d['discussion-graph:v1'] for d in docs if 'discussion-graph:v1' in d]
    actual = [r for g in graphs for r in g.get('vertices', [])]
    out['graph_vertices'] = len(actual)
    out['graph_modified_known'] = sum(bool(r.get('modified_timestamp')) for r in expected)
    shaped = [{'text': a.get('body') or ''} for a in actual]
    for i, (j, quality, exact) in match_replies(expected, shaped).items():
        if not (exact or quality >= .5):
            continue
        out['graph_body_corresponding'] += 1
        modified = expected[i].get('modified_timestamp')
        field = actual[j].get('modified')
        value = field.get('value') if isinstance(field, dict) else None
        if modified:
            out['graph_modified_exact'] += norm(value) == norm(modified)
            out['graph_modified_wrong'] += bool(value) and norm(value) != norm(modified)
    out['graph_modified_present'] = sum(bool(v.get('modified', {}).get('value')) for v in actual if isinstance(v.get('modified'), dict))
    return out
