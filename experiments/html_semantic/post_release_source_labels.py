"""Source-only table cell annotation with explicit DOM display boundaries.

The old corpus helpers joined every text node with a space. That invents
whitespace across inline markup (e.g. a number and its footnote marker).
Preserve source inline adjacency; insert only an explicit break or structural
block boundary, then normalize whitespace. This is independent of native
extractor observations.
"""
from __future__ import annotations


BLOCK = frozenset({
    'address', 'article', 'aside', 'blockquote', 'dd', 'div', 'dl', 'dt', 'fieldset',
    'figcaption', 'figure', 'footer', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'header',
    'hr', 'li', 'main', 'nav', 'ol', 'p', 'pre', 'section', 'table', 'tbody', 'td',
    'tfoot', 'th', 'thead', 'tr', 'ul',
})
OMIT = frozenset({'script', 'style', 'template', 'noscript', 'svg', 'input', 'button'})


def source_visible(node):
    if not isinstance(node.tag, str):
        return False
    return not (node.tag in OMIT or 'hidden' in node.attrib or node.get('aria-hidden') == 'true'
                or 'display:none' in ''.join(node.get('style', '').casefold().split()))


def cell_text(cell):
    """Use exact source text adjacency, not a rendered candidate or browser API."""
    parts = []

    def descend(node, own=True):
        if not source_visible(node):
            return
        if node.tag == 'br':
            parts.append(' ')
            return
        block = node.tag in BLOCK and not own
        if block:
            parts.append(' ')
        parts.append(node.text or '')
        for child in node:
            descend(child, False)
            # Tail text belongs to the visible parent, not the omitted child.
            parts.append(child.tail or '')
        if block:
            parts.append(' ')

    descend(cell)
    return ' '.join(''.join(parts).split())


def replace_table_cell_labels(root, structure):
    """Re-annotate text only from independently stored source grid coordinates.

    Structural geometry and source XPath must already be source-labelled.
    Abstain if the original physical row/cell count differs. Never interpret a
    source path against a different HTML parser than the original annotation.
    """
    for table in structure.get('tables', []):
        nodes = root.xpath(table['xpath'])
        if len(nodes) != 1 or nodes[0].tag != 'table':
            raise ValueError('source table path ambiguous')
        rows = nodes[0].xpath('./tr|./thead/tr|./tbody/tr|./tfoot/tr')
        if len(rows) != len(table['rows']):
            raise ValueError('source table rows changed')
        for row, labelled in zip(rows, table['rows']):
            cells = row.xpath('./td|./th')
            if len(cells) != len(labelled):
                raise ValueError('source table physical cells changed')
            for cell, label in zip(cells, labelled):
                label['text'] = cell_text(cell)
    return structure
