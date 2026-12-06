import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from followup_reserve import rows
from corpus_reserve import Exclusions, admit


class FreshReserveTest(unittest.TestCase):
    def test_languages_fail_closed(self):
        with TemporaryDirectory() as d:
            p=Path(d)/'ar.json'; p.write_text('{}')
            with self.assertRaises(ValueError):list(rows([p]))

    def test_source_annotations_and_history(self):
        with TemporaryDirectory() as d:
            root=Path(d); p=root/'lo.json'; output=root/'sealed';output.mkdir()
            data={'site':[{'uuid':'1','url':'https://test.example.com/article','html':'<article>First paragraph.</article>',
                 'annotations':[{'label':'text','text':'First paragraph.'},{'label':'text','text':'First paragraph.'},
                                {'label':'title','text':'Title'},{'label':'author','text':'Name'}]}]}
            p.write_text(json.dumps(data)); records=list(rows([p])); self.assertEqual(records[0][2],'First paragraph.')
            old=Exclusions(); old.add_identity('example.com',None,None)
            accepted,rejected=admit(old,records,output)
            self.assertEqual(len(accepted),0)
            self.assertEqual(rejected,{'ISPRAS-followup-language:historical-domain':1})

if __name__=='__main__':unittest.main()
