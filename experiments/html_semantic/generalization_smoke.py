"""Native synthetic activation positives (no private corpus access).

These fixtures adapt the corresponding authored D unit tests; each enabled
flag must add its specifically asserted source evidence in its own ablation
and in the full profile. Equal old-options outputs are independently checked.
"""
from __future__ import annotations

import hashlib
import json
from html import escape

from run_architecture_final import native
from run_followup_final import article_primary

P1 = ('FIRST Council officials released the full engineering inspection on Monday. '
      'The bridge repair schedule requires continued monitoring over the next six months, and the '
      'public consultation will be held at the municipal hall before the budget is submitted.')
P2 = ('SECOND The construction engineer explained the design to residents in a separate briefing. '
      'The selected material minimizes maintenance costs and preserves pedestrian access during the '
      'rainy season, with two temporary pedestrian routes to be clearly marked by the contractor.')
P3 = ('THIRD Several residents described a different concern about work at night. '
      'The procurement plan will include limits on operating hours near the school and hospital '
      'and publish updated progress measurements after each scheduled site visit.')
P4 = ('FOURTH The public record also documents a follow-up meeting with the local transport board. '
      'The independent inspectors will maintain an open log of corrective actions and the full '
      'project documentation will remain available for review at the library.')
FRAGMENTS = (f'<div><div><p>{P1}{P1}</p></div><div><p>{P2}</p></div>'
             f'<h2>Supplemental heading</h2><div><p>{P3}</p></div>'
             f'<div>Meaningful same-owner correction, not a paragraph.</div>'
             f'<blockquote><p>{P4}</p></blockquote>'
             "<figure><img src='photo.jpg' alt='Project site'><figcaption>Site photograph.</figcaption></figure>"
             '<table><tr><th>Route</th></tr><tr><td>17:30</td></tr></table>'
             '<aside><p>COMPLEMENTARY NOTICE</p></aside><nav><p>GLOBAL NAVIGATION</p></nav>'
             '<article><p>OTHER ARTICLE not part of this story</p></article>'
             '<div hidden><p>HIDDEN NOT BODY</p></div></div>')
UNKNOWN_FRAGMENTS = (f'<div><div><p>{P1}{P1}</p></div><div><p>{P2}</p></div>'
                     f'<div><p>{P3}</p></div><div><p>{P4}</p></div>'
                     '<article><p>OTHER ARTICLE NOT INCLUDED</p></article>'
                     '<dialog><p>MODAL NOT INCLUDED</p></dialog></div>')
TITLE = 'River engineering update'
UNKNOWN = (f"<html lang='fa'><head><meta property='og:type' content='article'>"
           f"<meta property='og:title' content='{TITLE}'></head><body><main><h1>{TITLE}</h1>"
           f'{UNKNOWN_FRAGMENTS}</main></body></html>')
TABLE_PROSE = ('The council published these independent observations following a review of the regional water infrastructure. '
               'Researchers collected measurements at designated locations over several weeks and submitted the results to the public meeting. ')
HEADER_TABLE = ("<table><thead><tr><th id='header-ref'>Measured year</th><th id='site'>Location</th></tr></thead>"
                "<tbody><tr><td headers='header-ref'>2042</td><td headers='site'>North</td></tr></tbody></table>")
HEADER = f"<article><div class='article-content'><p>{TABLE_PROSE*2}</p><p>{TABLE_PROSE*2}</p>{HEADER_TABLE}</div></article>"
SUPPORT_BODY = ('<h1>Annual report</h1><ul><li>'
                + 'The engineers examined recorded water levels for several weeks after the regional safety consultation. '*8
                + '</li></ul><p>These separate explanatory notes belong to the document but are not part of the selected compatibility body. A different observer recorded additional context.</p>'
                + '<table><thead><tr><th>Depth</th><th>Count</th></tr></thead><tbody><tr><td>14</td><td>18</td></tr></tbody></table>')
WIDGET_PAYLOAD = ('<p>Separate republishing source evidence from the publisher with additional contextual editorial attribution and a correction.</p>'*100)
WIDGET = ("<main><header><div id='republication-tracker-tool-modal' style='display:none' role='dialog' aria-modal='true' "
          "aria-labelledby='republish-modal-label' data-postid='42'><div id='republication-tracker-tool-modal-content' style='display:none'>"
          "<h2 id='republish-modal-label'>Republish this article</h2><textarea id='republication-tracker-tool-shareable-content' readonly>"
          + escape(WIDGET_PAYLOAD) + "</textarea></div></div></header><article id='post-42'><h1>Local library report</h1>"
          "<p>The local library has introduced a revised schedule for maintenance and restoration of public facilities. Residents can review the timetable and send comments regarding access and temporary changes.</p>"
          "<p>The council will publish a full written record of the consultation, and project managers will discuss the results at the next meeting.</p></article></main>")
CANONICAL = 'https://authored.invalid/article'
STRUCTURED_PAYLOAD = 'One source paragraph.\nCorrection is preserved.'
STRUCTURED = ('<html><head><link rel="canonical" href="' + CANONICAL + '"><script type="application/ld+json">'
              + json.dumps({'@context': 'https://schema.org', '@type': 'Article', 'url': CANONICAL, 'articleBody': STRUCTURED_PAYLOAD})
              + '</script></head><body><article><p>One source paragraph.</p><p>' + P1 + '</p></article></body></html>')
METADATA = ('<html lang="fa"><head><title>Editorial article</title><meta property="og:title" content="Editorial article - portal">'
            '<link rel="canonical" href="/story"><meta property="og:site_name" content="Gazette">'
            '<meta property="article:published_time" content="2026-01-01"><script type="application/ld+json">'
            '{"@type":"NewsArticle","publisher":{"@type":"Organization","name":"Source Publisher"}}</script></head>'
            '<article><h1>Editorial article</h1><p>Fresh report with sufficient text for the native extractor.</p><p>'
            + P1 + '</p></article><section class="comments"><h1>Reader heading</h1><span class="author">Reader</span></section></html>')


def phpbb_post(i):
    link = f'./viewtopic.php?p={i}#p{i}'
    return (f"<div id='p{i}' class='post has-profile'><div class='inner'><dl class='postprofile' id='profile{i}'>"
            f"<dt><a class='username' href='./member.php?u={i}'>Reader {i}</a></dt></dl><div class='postbody'><div id='post_content{i}'>"
            f"<h3><a href='{link}'>Topic {i}</a></h3><p class='author'><a href='{link}'>Post</a><strong>"
            f"<a class='username' href='./member.php?u={i}'>Reader {i}</a></strong><time datetime='2026-03-01T10:00:00Z'>March 1</time></p>"
            f"<div class='content'>The reader reports the schedule change.<br>Separate useful continuation. {i}"
            "<blockquote>A quoted witness statement.</blockquote></div><div class='notice'>A retained post-specific ancillary notice.</div>"
            "</div></div><div class='back2top'><a href='#top'>Top</a></div></div></div>")


FORUM = ("<body class='section-viewtopic'><div class='page-body' role='main'>"
         "<h2 class='topic-title'><a href='./viewtopic.php?t=1'>Topic heading</a></h2>"
         + phpbb_post(1) + phpbb_post(2) + '</div></body>')


def doc(row):
    return article_primary(row)[0]


def text(row):
    return doc(row).get('text', '')


def alternatives(row):
    return [v for d in row['documents'] for v in d.get('alternate-representations:v1', {}).get('representations', [])]


def tables(row):
    return doc(row).get('ownership-region:v1', {}).get('tables', [])


def table_has(row, marker):
    return any(t.get('status') == 'complete' and any(a.get('text') == marker and a.get('header') for a in t.get('anchors', [])) for t in tables(row))


def vertices(row):
    return [v for d in row['documents'] for v in d.get('discussion-graph:v1', {}).get('vertices', [])]


def fragment_positive(row):
    return 'FOURTH' in text(row) and 'SECOND' in text(row) and 'OTHER ARTICLE' not in text(row) and 'HIDDEN NOT BODY' not in text(row)


def unknown_positive(row):
    return fragment_positive(row) and doc(row).get('type') == 'other' and doc(row).get('selection') == 'compatibility-fallback'


def support_positive(row):
    return table_has(row, 'Depth') and 'recorded water levels' in text(row) and 'separate explanatory notes' not in text(row)


def widget_positive(row):
    return any(a.get('kind') == 'republishControl' and a.get('payload') == WIDGET_PAYLOAD and a.get('sourceOwnerEvidence') == 'declaredPostIdentifier' for a in alternatives(row))


def structured_positive(row):
    return any(a.get('kind') == 'structuredNewsBody' and a.get('payload') == STRUCTURED_PAYLOAD and a.get('sourceOwnerEvidence') == 'declaredCanonicalPage' for a in alternatives(row))


def discussion_positive(row):
    v = vertices(row)
    return len(v) == 2 and all(
        x.get('sourceId') == f'p{i}' and x.get('author', {}).get('value') == f'Reader {i}'
        and x.get('posted', {}).get('value') == '2026-03-01T10:00:00Z'
        and 'Separate useful continuation' in x.get('explicitBody', x.get('body', ''))
        and 'ancillary notice' not in x.get('explicitBody', x.get('body', ''))
        for i, x in enumerate(v, 1))


FIXTURES = {
    'recover-fragmented-editorial': ('<article>' + FRAGMENTS + '</article>', fragment_positive),
    'recover-unclassified-editorial': (UNKNOWN, unknown_positive),
    'repair-source-table-headers': (HEADER, lambda row: table_has(row, 'Measured year') and '2042' in text(row)),
    'include-document-support': ('<main>' + SUPPORT_BODY + '</main>', support_positive),
    'include-primary-column-support': ("<div class='main_col'>" + SUPPORT_BODY + '</div>', support_positive),
    'generalize-alternates': (WIDGET, widget_positive),
    'generalize-structured-alternates': (STRUCTURED, structured_positive),
    'generalize-discussion': (FORUM, discussion_positive),
    'reconcile-source-evidence': (METADATA, lambda row: doc(row).get('metadata', {}).get('title') == 'Editorial article'),
}


def verify_activation_positive(modes, binaries, output):
    root = output / 'activation-authored'
    root.mkdir()
    checks = {}
    for flag, (markup, positive) in FIXTURES.items():
        label = 'only-' + flag
        if label not in modes:
            continue
        raw = markup.encode()
        name = flag + '.html'
        (root / name).write_bytes(raw)
        gold = flag + '.txt'
        (root / gold).write_text('Authored fixture; scoring uses positive evidence, not this dummy reference.')
        case = dict(path=name, sha256=hashlib.sha256(raw).hexdigest(), gold=gold,
                    reference_sha256=hashlib.sha256((root / gold).read_bytes()).hexdigest(), url=CANONICAL,
                    publisher_family='authored.invalid', registrable_domain='authored.invalid',
                    language='en', page_type='article')
        observed = {m: native(binaries[m], modes[m], [case], root, False)[0]
                    for m in ('prior', 'candidate-old-options', label, 'combined')}
        if observed['prior'] != observed['candidate-old-options']:
            raise ValueError(f'disabled prior parity failed: {flag}')
        if positive(observed['prior']) or not positive(observed[label]) or not positive(observed['combined']):
            raise ValueError(f'activation authored witness failed: {flag}')
        checks[flag] = 'native-positive-isolated-and-combined; disabled-prior-exact'
    return checks
