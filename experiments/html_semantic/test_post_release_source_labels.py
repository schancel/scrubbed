import unittest
import base64
from lxml import html
from post_release_source_labels import cell_text, replace_table_cell_labels, meaningful_lazy_images


class SourceCellLabels(unittest.TestCase):
    def test_inline_text_adjacency_not_invented(self):
        cell = html.fragment_fromstring('<td>246<sup>1</sup> <abbr title="units">kg</abbr> <a href="#">12</a>,5</td>')
        self.assertEqual(cell_text(cell), '2461 kg 12,5')

    def test_explicit_break_and_blocks_separate(self):
        cell = html.fragment_fromstring('<td>first<br>second<div>third<span>4</span></div>last</td>')
        self.assertEqual(cell_text(cell), 'first second third4 last')

    def test_hidden_text_excluded_but_tail_retained(self):
        cell = html.fragment_fromstring('<td>left<span hidden>private</span>right<script>ignored</script> end</td>')
        self.assertEqual(cell_text(cell), 'leftright end')

    def test_exact_geometry_required_and_unchanged(self):
        root = html.fromstring('<table><tr><th colspan="2">A<sup>1</sup></th></tr></table>')
        text = {'tables':[{'xpath':'/html/body/table','rows':[[{'row':0,'column':0,'rowspan':1,'colspan':2,'header':True,'text':'A 1'}]]}]}
        fixed = replace_table_cell_labels(root.getroottree(), text)
        self.assertEqual(fixed['tables'][0]['rows'][0][0], {'row':0,'column':0,'rowspan':1,'colspan':2,'header':True,'text':'A1'})
        text['tables'][0]['rows'][0].append({'text':'unexpected'})
        with self.assertRaises(ValueError):
            replace_table_cell_labels(root.getroottree(), text)


    def test_same_count_changed_geometry_rejected(self):
        root = html.fromstring('<table><tr><td colspan="2">A</td></tr></table>')
        structure = {'tables':[{'xpath':'/html/body/table','rows':[[{'row':0,'column':0,'rowspan':1,'colspan':2,'header':True,'text':'A'}]]}]}
        with self.assertRaises(ValueError):
            replace_table_cell_labels(root.getroottree(), structure)
        structure['tables'][0]['rows'][0][0]['header'] = False
        structure['tables'][0]['rows'][0][0]['colspan'] = 1
        with self.assertRaises(ValueError):
            replace_table_cell_labels(root.getroottree(), structure)

    def test_lazy_label_requires_independent_positive(self):
        placeholder = 'data:image/svg+xml;base64,' + base64.b64encode(b'<svg xmlns="http://www.w3.org/2000/svg" width="1" height="1"></svg>').decode()
        image = f'<img class="lazyload" src="{placeholder}" data-src="https://example.test/a.jpg" data-srcset="https://example.test/a.jpg 100w, https://example.test/b.jpg 200w" alt="A">'
        structure = {'images':[{'src':placeholder,'alt':'A'}]}
        root = html.fromstring('<figure>'+image+'</figure>')
        rows = meaningful_lazy_images(root.getroottree(), structure)
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]['meaningful_src'], 'https://example.test/a.jpg')
        self.assertEqual(structure['images'][0]['src'], placeholder)
        for wrong in ('<div>'+image+'</div>', '<figure hidden>'+image+'</figure>', '<figure>'+image.replace('a.jpg 100w','c.jpg 100w')+'</figure>'):
            self.assertEqual(meaningful_lazy_images(html.fromstring(wrong).getroottree(), structure), [])


if __name__ == '__main__':
    unittest.main()
