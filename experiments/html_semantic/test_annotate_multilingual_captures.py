"""Redistributable synthetic checks; never opens private captures."""
import unittest
from lxml import html
from annotate_multilingual_captures import annotate, source_roots, visible_blocks, structure

PARA = "A sufficiently substantive independently composed editorial paragraph for a source owner boundary."
SECOND = "Another full paragraph records a different fact, in source order."

class SourceAnnotationTests(unittest.TestCase):
    def test_visible_blocks_skip_hidden_script_and_citations(self):
        root = html.fromstring('<div><p>First <em>inline</em> sentence <sup class="reference">[1]</sup>.</p>'
                               '<div hidden>invisible</div><script>hidden2</script>'
                               '<p>Second visible line.</p><figure><img src="/asset"><figcaption>Caption</figcaption></figure></div>')
        self.assertEqual(visible_blocks(root), ['First inline sentence .', 'Second visible line.', 'Caption'])

    def test_wiki_main_namespace_and_reference_boundary(self):
        data = f'<html><body class="mediawiki ns-0"><h1>Article</h1><div id="mw-content-text"><div class="mw-parser-output">' \
            f'<section><p><b>【2025年6月29日讯】</b></p><p>{PARA}</p><p>{SECOND}</p></section>' \
            '<section><div class="mw-heading"><h2>消息來源</h2></div><ul><li>External source</li></ul></section>' \
            '</div></div><footer><li id="footer-info-copyright"><a href="https://creativecommons.org/licenses/by/4.0/">CC</a></li></footer></body></html>'
        r = dict(host='zh.wikinews.org', language='zh',url='https://zh.wikinews.org/wiki/Example')
        goldrow,gold=annotate(r,data.encode())
        self.assertEqual(gold,PARA+'\n\n'+SECOND)
        self.assertEqual(goldrow['metadata']['publish_date'],'【2025年6月29日讯】')
        self.assertNotIn('External source',gold)
        self.assertEqual(len(goldrow['source_xpaths']),2)
        self.assertIsNone(goldrow['metadata']['author'])
        with self.assertRaisesRegex(ValueError,'not-main-namespace'):
            annotate(r,data.replace('ns-0','ns-4').encode())

    def test_groundup_rights_requires_article_specific_footer(self):
        r=dict(host='groundup.org.za',language='en',url='https://groundup.org.za/article/example/')
        data = f'<html><head><meta property="article:published_time" content="2020-02-01T12:00:00Z">' \
            '<meta property="article:modified_time" content="2020-02-02T12:00:00Z"></head>' \
            f'<body><article><h1>Article</h1><div id="article_body"><p>{PARA}</p><p>{SECOND}</p></div>' \
            '<div id="letters"><p>Reader comment</p></div><div id="article_copyright">' \
            '<a href="https://creativecommons.org/licenses/by-nd/4.0/">CC</a></div></article></body></html>'
        row,gold=annotate(r,data.encode())
        self.assertNotIn('Reader comment',gold)
        self.assertEqual(row['metadata']['publish_date'],'2020-02-01T12:00:00Z')
        self.assertEqual(row['metadata']['modified_date'],'2020-02-02T12:00:00Z')
        with self.assertRaisesRegex(ValueError,'license-not-visible'):
            annotate(r,data.replace('article_copyright','generic_footer').encode())

    def test_scidev_body_excludes_hidden_republication_popup(self):
        data=f'<body><h1>Article</h1><div class="republish-popup"><p>{PARA} Duplicate</p></div>' \
            f'<div class="fl-module-fl-post-content"><div class="fl-module-content"><p>{PARA}</p><p>{SECOND}</p></div></div>' \
            '<div class="heading-link">كتب: صاحب المقالة</div></body>'
        row,gold=annotate(dict(host='www.scidev.net',language='ar',url='https://www.scidev.net/mena/news/example/'),data.encode())
        self.assertEqual(gold,PARA+'\n\n'+SECOND)
        self.assertEqual(row['metadata']['author'],'صاحب المقالة')

    def test_persian_join_controls_and_owner_units(self):
        first=PARA+' می‌رسد'
        data=f'<html><body><main><article><h1>Title</h1><div class="post__author">نویسنده</div>' \
            f'<div class="post__content"><div class="blocks"><div class="blocks__unit"><p>{first}</p></div>' \
            '<aside class="promoted-slot"><p>Promoted</p></aside>' \
            f'<div class="blocks__unit"><p>{SECOND}</p></div>' \
            '<article class="blocks__unit post-series"><p>Related story</p></article>' \
            '</div></div></article></main></body></html>'
        row,gold=annotate(dict(host='www.radiozamaneh.com',language='fa',url='https://www.radiozamaneh.com/1/'),data.encode())
        self.assertEqual(gold,first+'\n\n'+SECOND)
        self.assertEqual(gold.count('\u200c'),1)
        self.assertEqual(row['metadata']['author'],'نویسنده')

    def test_structure_preserves_explicit_table_cell_spans(self):
        root=html.fromstring('<div><table><thead><tr><th rowspan="2">A</th><th colspan="2">B</th></tr>'
                             '<tr><th>C</th><th>D</th></tr></thead><tbody><tr><td>X</td><td>Y</td><td>Z</td></tr></tbody></table></div>')
        table=next(x for x in structure([root]) if x['role']=='table')
        self.assertEqual(table['rows'][0],[{'text':'A','tag':'th','rowspan':'2','colspan':'1'},
                                          {'text':'B','tag':'th','rowspan':'1','colspan':'2'}])
        self.assertEqual(len(table['rows']),3)

if __name__=='__main__':unittest.main()
