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


def checked_residual(a):
    """Validate all UTF-8 source coordinates and exact interval complement."""
    raw=a.get('payload','').encode('utf-8')
    matched=[]
    last=0
    for span in a.get('paragraphSpans',[]):
        begin,end=span.get('begin'),span.get('end')
        if type(begin) is not int or type(end) is not int or not last <= begin < end <= len(raw):
            return None
        try:raw[begin:end].decode('utf-8')
        except UnicodeDecodeError:return None
        if span.get('witnessNode') is not None:
            if type(span['witnessNode']) is not int or span['witnessNode']<0:return None
            matched.append((begin,end))
        last=end
    wanted=[];cursor=0
    for begin,end in matched:
        if cursor<begin:wanted.append((cursor,begin))
        cursor=end
    if cursor<len(raw):wanted.append((cursor,len(raw)))
    actual=[]
    for span in a.get('uncorroboratedRanges',[]):
        begin,end=span.get('begin'),span.get('end')
        if type(begin) is not int or type(end) is not int:return None
        actual.append((begin,end))
    if actual!=wanted:return None
    try:return norm(' '.join(payload_text(raw[b:e].decode('utf-8')) for b,e in wanted))
    except UnicodeDecodeError:return None


def region_blocks(case,root,region):
    blocks=region.get('blocks',[])
    if 'block_texts' in region:return region['block_texts']
    if not any(b.startswith('/') for b in blocks):return blocks
    # Independently sealed reference was written in source XPath block order.
    # Never compare XPath strings themselves with rendered output.
    if root is None or not case.get('gold'):raise ValueError('missing sealed editorial source gold')
    texts=(root/case['gold']).read_text(encoding='utf-8').split('\n\n')
    paths=case.get('source_xpaths',[])
    if len(texts)!=len(paths) or len(set(paths))!=len(paths):raise ValueError('source block mapping mismatch')
    index=dict(zip(paths,texts))
    return [index[b] for b in blocks]


def metrics(case, row, root=None):
    out = Counter(pages=1)
    docs = row.get('documents', [])
    if 'alternate_representations' in case:
        gold = case['alternate_representations']
        alt_sections=[d.get('alternate-representations:v1',{}) for d in docs]
        actual=[v for section in alt_sections for v in section.get('representations',[])]
        for section in alt_sections:
            route=section.get('routing')
            if route is None:continue
            out['alternate_protected_routes']+=1
            valid=type(route.get('replacementOwnerRoot')) is int and route['replacementOwnerRoot']>=0 and any(
                a.get('sourceNode')==route.get('excludedControl') and a.get('sourceArticleRoot')==route['replacementOwnerRoot']
                for a in section.get('representations',[]))
            out['alternate_invalid_protected_routes']+=not valid
        out['alternate_expected'] = len(gold)
        out['alternate_emitted'] = len(actual)
        out['alternate_residual_expected'] = sum(len(g.get('residual_paragraphs', [])) for g in gold)
        edges = []
        kinds = {'republish-control': 'republishControl', 'structured-news-body': 'structuredNewsBody', 'structured-articleBody': 'structuredNewsBody'}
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
            residual = checked_residual(a)
            out['alternate_invalid_ranges'] += residual is None
            if residual is None:
                continue
            expected_residual=[norm(t) for t in g.get('residual_paragraphs',[]) if norm(t)]
            actual_hits=Counter()
            for marker in expected_residual:
                if actual_hits[marker] < residual.count(marker):
                    actual_hits[marker]+=1
            out['alternate_residual_exact']+=sum(actual_hits.values())
            # Gold residual labels are independent primary-noncorrespondence
            # annotations. Known corroborated source chunks in residual output
            # are false residuals; opaque/unlabelled ranges remain unknown.
            known_chunks=[norm(t) for t in g.get('source_text','').split('\n\n') if norm(t)]
            corroborated=Counter(known_chunks)-Counter(expected_residual)
            for marker,count in corroborated.items():
                out['alternate_false_known_residuals']+=min(count,residual.count(marker))
        out['alternate_unmatched_emitted']=len(actual)-len(used_actual)
    editorial=[r for r in case.get('ownership_regions',[]) if r['role']=='editorial']
    candidates=[d for d in docs if d['type']=='article' or d.get('selection')=='compatibility-fallback']
    candidate_text=[norm(visible_markdown(d.get('text',''))) for d in candidates]
    gold_blocks=[[norm(b) for b in region_blocks(case,root,r) if norm(b)] for r in editorial]
    out['editorial_regions_expected']=len(editorial)
    out['editorial_candidate_documents']=len(candidates)
    out['editorial_blocks_expected']=sum(len(b) for b in gold_blocks)
    # Content correspondence is NOT identity/source ownership. Assign one
    # candidate to at most one independently annotated region. Exact source
    # owner identity is unknown with XPath-vs-native-ordinal representations.
    edges=[]
    for i,blocks in enumerate(gold_blocks):
        for j,text in enumerate(candidate_text):
            hits=sum(b in text for b in blocks)
            if hits and 2*hits>=len(blocks):edges.append((-hits,i,j))
    used_i=set();used_j=set()
    for negative,i,j in sorted(edges):
        if i in used_i or j in used_j:continue
        used_i.add(i);used_j.add(j)
        out['editorial_regions_content_corresponding']+=1
        out['editorial_blocks_exact']-=negative
    out['editorial_unmatched_candidate_documents']=len(candidates)-len(used_j)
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
