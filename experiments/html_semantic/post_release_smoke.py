"""Authored native activation witnesses for the post-v1.2.0 options.

Each fixture is synthetic, based on the feature contract and native unit
fixtures, not an admitted source page. No source identity is retained.
"""
import base64
import hashlib
from html import escape
from run_architecture_final import native
from generalization_smoke import doc, text, alternatives, tables, vertices, CANONICAL
from evaluate_general_pages import visible_markdown

FIRST=('First, the independent engineering team presented the preliminary cost estimates to residents. '
       'The minutes contain the detailed schedule and the date for a follow-up public hearing. '
       'The report is available for review at the local archive.')
SECOND=('Second, residents asked how the proposed repairs would affect the surrounding neighborhood. '
        'The committee will discuss traffic access, school schedules and the timetable for public updates. '
        'Additional observations will be recorded in the next engineering inspection.')
BODY=f'<p>{FIRST}</p><p>{SECOND}</p>'
RAW='<p>Science &amp; civic reporting &lt;example&gt;.</p><p><a href="https://example.test/?id=story">Publisher&nbsp;attribution &#x2014; details.</a></p><p>Unique correction.</p>'
ALT=f'<article><p>Science &amp; civic reporting &lt;example&gt;.</p><p>Publisher attribution &#x2014; details.</p>{BODY}</article><textarea class="republish">{escape(RAW)}</textarea>'
UI_PAYLOAD=f'<div class="source"><p>{FIRST}</p><p>{SECOND}</p><p>Correction remains.</p></div>'
UI=(f'<article>{BODY}</article><div class="fl-module fl-module-button fl-node-a1b2c3d4 republish-popup">'
    '<a class="fl-button fl-button-lightbox fl-node-a1b2c3d4" role="button" tabindex="0" aria-haspopup="dialog"></a>'
    '<div class="fl-node-a1b2c3d4 fl-button-lightbox-content mfp-hide"><div class="republish-popup">'
    f'<textarea class="form-control">{escape(UI_PAYLOAD)}</textarea></div></div></div>')
META=(f'<head><title>Local services update | Portal name</title><meta name="DC.publisher" content="Civic authority">'
      '<meta name="DC.date.issued" content="2026-01-02"></head><main><article itemscope itemtype="https://schema.org/NewsArticle">'
      f'<h1 itemprop="headline">Local services update</h1>{BODY}</article></main>')


def post(i):
    return (f'<tr id="post-{i}"><td class="author"><p class="username"><a href="/user/individual">Reader {i}</a></p>'
            '<p>Unassigned author profile context.</p></td><td class="post"><div class="postinfo">'
            f'<a class="action action_quote" href="https://authored.invalid/post/{i}/quote/">Quote</a>'
            f'<a href="https://authored.invalid/post/{i}/" title="Post">Display time yesterday</a></div>'
            f'<div class="text"><p>Independently authored reader body {i}.</p><blockquote>Quoted source prose.</blockquote></div></td></tr>')


FORUM='<body><main id="main"><div class="topic_box"><h2>Discussion topic title</h2><div class="topic_box_content">Unassigned topic context.<a class="action action_reply" href="https://authored.invalid/topic/local-discussion/reply/">Reply</a></div></div><table class="topic"><tbody>'+post(31)+post(32)+'</tbody></table><div class="topic_box"><div class="topic_box_content">Source forum context.<a class="action action_reply" href="https://authored.invalid/topic/local-discussion/reply/">Reply again</a></div></div><div class="pathbar"><div class="pagination">Source navigation.</div></div></main></body>'
TITLE='Municipal infrastructure review'
TIE_BODY=f'<div class="document-copy">{BODY}</div>'
TIE=(f'<html lang="en"><head><title>{TITLE} _ Public Record</title><meta name="description" content="{TITLE}">'
     f'<meta name="publishdate" content="2026-12-05"></head><body><div><form method="post" action="/print"><h1>{TITLE}</h1>'
     f'{TIE_BODY}<textarea name="request"></textarea></form></div><section><h2>{TITLE}</h2>{TIE_BODY}</section></body></html>')
ZH_TITLE='社区道路工程进度公告'
ZH1='市民代表在公开会议上讨论道路工程进度，工程团队公布阶段性检查记录和后续工作安排。'
ZH2='有关部门将继续记录现场测量结果，并在完成临时设施设置后更新交通组织方案。'
ZH3='公共会议记录明确列出了各项工程的职责、审查程序与预计完成时间，后续报告会向社区公开。'
LIST=(f'<html lang="zh"><head><meta property="og:type" content="article"><meta property="og:title" content="{ZH_TITLE}"></head>'
      f'<body><form><div><h3>{ZH_TITLE}</h3><div><p><span><ol><li>{ZH1*3}</li><li>{ZH2*3}</li><li>{ZH3*2}</li>'
      '</ol></span></p></div></div></form></body></html>')
SCOPED_TABLE=('<table><tbody><tr><th scope="col">&nbsp;</th><th scope="col">Depth</th><th scope="col">Count</th></tr>'
              '<tr><th scope="row">North</th><td>14</td><td>18</td><td></td></tr><tr><th scope="row">South</th><td>17</td><td>21</td></tr></tbody></table>')
SUPPORT=('<main><h1>Annual report</h1><ul><li>'+
         'The engineers examined recorded water levels for several weeks after the regional safety consultation. '*8+
         '</li></ul><p>These separate explanatory notes belong to the document but are not part of the selected compatibility body. A different observer recorded additional context.</p>'+SCOPED_TABLE+'</main>')
PLACEHOLDER='data:image/svg+xml;base64,'+base64.b64encode(b"<svg xmlns='http://www.w3.org/2000/svg' width='1' height='1'></svg>").decode()
IMAGE='https://example.invalid/large.png'
PROSE='County officials examined the regional water safety report and consulted residents about the findings. '
LAZY=(f'<main><article><h1>Water safety</h1><p>{PROSE*5}</p><figure><img class="lazyload" src="{PLACEHOLDER}" data-src="{IMAGE}" '
      f'data-srcset="https://example.invalid/small.png 100w, {IMAGE} 900w" alt="Editorial photograph"><figcaption>Editorial photograph</figcaption></figure><p>{PROSE*4}</p></article></main>')


def lexical_positive(r):
    return any(a.get('payload')==RAW and a.get('comparisonMethod')=='decodedSerializedText' and
               sum(p.get('witnessNode') is not None for p in a.get('paragraphSpans',[]))>=2 for a in alternatives(r))


def ui_positive(r):
    return any(a.get('payload')==UI_PAYLOAD and a.get('sourceControlEvidence')=='declaredUiControl' and
               a.get('sourceArticleRoot') is None and not a.get('protectedRoutingEligible') for a in alternatives(r))


def discussion_positive(r):
    return len(vertices(r))==2 and any(v.get('author',{}).get('value')=='Reader 31' for v in vertices(r))


def meta_positive(r):
    return doc(r).get('metadata',{}).get('publisher_name')=='Civic authority'


def lazy_positive(r):
    return IMAGE in text(r) and any(v.get('target')==IMAGE and v.get('placeholder')==PLACEHOLDER and v.get('matchedWidth')==900
          for v in doc(r).get('ownership-region:v1',{}).get('lazyImageReferences',[]))


FIXTURES={
 'corroborate-alternate-markup':(ALT,lexical_positive),
 'generalize-ui-controls':(UI,ui_positive),
 'generalize-conventional-discussion':(FORUM,discussion_positive),
 'reconcile-owned-metadata':(META,meta_positive),
 'include-scoped-header-row-support':(SUPPORT,lambda r: any(t.get('status')=='complete' and t.get('rows')==3 and t.get('columns')==4 and len(t.get('anchors',[]))==10 for t in tables(r))),
 'recover-equivalent-editorial-ties':(TIE,lambda r:FIRST in visible_markdown(text(r)) and SECOND in visible_markdown(text(r)) and visible_markdown(text(r)).count(FIRST)==1),
 'recover-complete-native-list':(LIST,lambda r:all(x in text(r) for x in (ZH1,ZH2,ZH3))),
 'recover-source-lazy-images':(LAZY,lazy_positive),
}


def verify_activation_positive(modes,binaries,output):
    root=output/'new-activation-authored';root.mkdir()
    checks={}
    for label in sorted(modes):
        if not label.startswith('only-'):continue
        flag=label[5:]
        if flag not in FIXTURES:raise ValueError('missing authored witness for activated flag')
        markup,positive=FIXTURES[flag];raw=markup.encode();name=flag+'.html';gold=flag+'.txt'
        (root/name).write_bytes(raw);(root/gold).write_text('Synthetic native activation witness.')
        c=dict(path=name,sha256=hashlib.sha256(raw).hexdigest(),gold=gold,
               reference_sha256=hashlib.sha256((root/gold).read_bytes()).hexdigest(),url=CANONICAL,
               publisher_family='authored.invalid',registrable_domain='authored.invalid',language='en',page_type='article')
        observed={m:native(binaries[m],modes[m],[c],root,False)[0] for m in ('prior','candidate-old-options',label,'combined')}
        if observed['prior']!=observed['candidate-old-options']:
            raise ValueError('disabled authored parity failed: '+flag)
        if positive(observed['prior']) or not positive(observed[label]) or not positive(observed['combined']):
            raise ValueError('native activation witness failed: '+flag)
        checks[flag]='native-positive-isolated-and-combined; disabled-prior-exact'
    return checks
