import tempfile
import unittest
from pathlib import Path
from evaluate_generalization_editorial import article_metrics


class GeneralizationEditorialTests(unittest.TestCase):
    def test_sealed_structure_does_not_reparse_with_different_tree(self):
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory)
            (root/'article.txt').write_text('Visible body with an illustrated example.')
            # XPath deliberately not valid in alternate parser. The independent
            # sealed text and structure gold remain authoritative.
            case={'gold':'article.txt','path':'not-reparsed.html','source_xpaths':['/html/body/main/p[7]'],
                  'structure':{'paragraphs':[{'text':'Visible body with an illustrated example.'}],
                               'captions':[{'text':'An example caption.'}]}}
            row={'documents':[{'type':'article','text':'Visible body with an illustrated example.\n\nAn example caption.'}]}
            r=article_metrics(case,row,root,case)
            self.assertEqual(r['structure_gold:paragraph'],1)
            self.assertEqual(r['structure_gold:caption'],1)
            self.assertEqual(r['structure_count_overlap:caption'],1)
            self.assertEqual(r['nonempty'],1)


if __name__=='__main__':
    unittest.main()
