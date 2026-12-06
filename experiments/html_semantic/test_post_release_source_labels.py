import unittest
from lxml import html
from post_release_source_labels import cell_text, replace_table_cell_labels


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


if __name__ == '__main__':
    unittest.main()
