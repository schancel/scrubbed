"""Editorial scoring from frozen text and structure, without reparsing XPath.

HTML5 and legacy tree parsers may disagree about recovery of malformed nav
ancestors. The source-annotator already froze exact text and structural
references from its independent source parser; interpreting those XPaths with
another parser can identify a different node or fail. Treat XPath as source
provenance, not a second source of labels.
"""
from collections import Counter
from run_followup_final import article_metrics as previous_article_metrics, article_primary
from evaluate_general_pages import visible_markdown
from evaluate_partial_replies import norm
from evaluate_structure import features


def article_metrics(case, row, root, target):
    structure = target.get('structure')
    if structure is None:
        return previous_article_metrics(case, row, root, target)
    # All text metrics and ordered block retention remain the previous audited
    # implementation; bypass only re-interpretation of source XPath.
    stripped = {k: v for k, v in target.items() if k != 'source_xpaths'}
    result = previous_article_metrics(case, row, root, stripped)
    doc, _ = article_primary(row)
    text = doc.get('text', '')
    counts, _ = features(text)
    visible = norm(visible_markdown(text))
    gold = Counter()
    for key, role in (('headings','heading'), ('paragraphs','paragraph'), ('list_items','list_item'),
                      ('quotes','quote'), ('images','image'), ('captions','caption'), ('code','code')):
        if key in structure:
            gold[role] = len(structure[key])
    if 'tables' in structure:
        gold['table'] = len(structure['tables'])
        gold['table_row'] = sum(len(t.get('rows', [])) for t in structure['tables'])
    result['rich_gold_pages'] = 1
    for role, count in gold.items():
        result['structure_gold:'+role] = count
        if role == 'caption':
            # Caption text evidence, not count overlap. Exact repeated labels
            # can earn only as many credits as observed occurrences.
            markers = Counter(norm(c.get('text')) for c in structure.get('captions', []) if norm(c.get('text')))
            result['structure_count_overlap:'+role] = sum(min(n, visible.count(mark)) for mark, n in markers.items())
        else:
            result['structure_count_overlap:'+role] = min(count, counts[role])
            result['structure_output:'+role] = counts[role]
    return result
