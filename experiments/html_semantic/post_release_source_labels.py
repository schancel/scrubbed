"""Source-only table cell annotation with explicit DOM display boundaries.

The old corpus helpers joined every text node with a space. That invents
whitespace across inline markup (e.g. a number and its footnote marker).
Preserve source inline adjacency; insert only an explicit break or structural
block boundary, then normalize whitespace. This is independent of native
extractor observations.
"""
from __future__ import annotations

import base64
from urllib.parse import urlsplit
from xml.etree import ElementTree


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
        occupied = set()
        updates = []
        for row_index, (row, labelled) in enumerate(zip(rows, table['rows'])):
            cells = row.xpath('./td|./th')
            if len(cells) != len(labelled):
                raise ValueError('source table physical cells changed')
            column = 0
            for cell, label in zip(cells, labelled):
                while (row_index, column) in occupied:
                    column += 1
                row_span = int(cell.get('rowspan', '1'))
                column_span = int(cell.get('colspan', '1'))
                if not (1 <= row_span <= 128 and 1 <= column_span <= 128):
                    raise ValueError('unsupported source table span')
                geometry = dict(row=row_index, column=column, rowspan=row_span,
                                colspan=column_span, header=cell.tag == 'th')
                if any(label.get(k) != v for k, v in geometry.items()):
                    raise ValueError('source table geometry changed')
                area = {(r, c) for r in range(row_index, row_index + row_span)
                        for c in range(column, column + column_span)}
                if occupied & area:
                    raise ValueError('overlapping source cell span')
                occupied.update(area)
                column += column_span
                updates.append((label, cell_text(cell)))
        for label, text in updates:
            label['text'] = text
    return structure



def meaningful_lazy_images(root, structure):
    """Separate explicit, independently corroborated lazy src from raw src gold.

    Require a visible figure image, a one-pixel empty SVG placeholder, same
    explicit HTTPS source in data-src and width-qualified data-srcset, and
    a raw image already in the editorial structure labels. Never fetch a URL.
    """
    raw_images = [(x.get('src'), x.get('alt', '')) for x in structure.get('images', [])]
    out = []
    for image in root.xpath('.//figure//img[@data-src and @data-srcset]'):
        if not all(source_visible(n) for n in [image, *image.iterancestors()]):
            continue
        placeholder = image.get('src', '')
        raw_key = (placeholder, image.get('alt', ''))
        if raw_key not in raw_images or 'lazyload' not in image.get('class', '').split():
            continue
        prefix = 'data:image/svg+xml;base64,'
        if not placeholder.startswith(prefix) or len(placeholder) > 256:
            continue
        try:
            svg = ElementTree.fromstring(base64.b64decode(placeholder[len(prefix):], validate=True))
            if (svg.tag != '{http://www.w3.org/2000/svg}svg' or len(svg) or
                (svg.text or '').strip() or svg.attrib != {'width': '1', 'height': '1'}):
                continue
            src = image.get('data-src')
            parts = urlsplit(src)
            if parts.scheme != 'https' or not parts.hostname or parts.username or parts.password:
                continue
            entries = [x.strip().split() for x in image.get('data-srcset').split(',')]
            if any(len(x) != 2 or not x[1].endswith('w') or not x[1][:-1].isdigit() or
                   int(x[1][:-1]) < 1 for x in entries):
                continue
            if sum(x[0] == src for x in entries) != 1:
                continue
        except (ValueError, ElementTree.ParseError):
            continue
        raw_images.remove(raw_key)
        out.append(dict(xpath=image.getroottree().getpath(image), raw_src=placeholder,
                        meaningful_src=src, alt=raw_key[1], evidence='explicit-lazy-srcset-width'))
    return out
