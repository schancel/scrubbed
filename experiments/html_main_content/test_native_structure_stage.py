"""Authored real-stage regressions; set SCRUBD_STRUCTURE_STAGE to native probe."""
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from evaluate_structural_alignment import private_probe, markdown_structure


@unittest.skipUnless(os.environ.get("SCRUBD_STRUCTURE_STAGE"),"native structure stage probe not provided")
class NativeStructureStage(unittest.TestCase):
    def render(self, content, options="{}",whole=False):
        with TemporaryDirectory() as tmp:
            path=Path(tmp)/"fixture.html"
            body="<article><p>"+("Independent municipal planning report. "*12)+"</p>"+content+"</article>"
            path.write_text(body)
            command=[os.environ["SCRUBD_STRUCTURE_STAGE"],*(["--whole"] if whole else []),"--options",options]
            [row]=private_probe(command,[path])
            self.assertEqual(row["status"],"selected")
            return row["text"]

    def test_explicit_spans_and_headerless(self):
        html="<table><tr><td rowspan='2'>Office</td><td>Open</td></tr><tr><td>Closed</td></tr></table>"
        for whole in (False,True):
            with self.subTest(whole=whole):
                base=self.render(html,'{"gfm-headerless-tables":true}',whole)
                legacy=markdown_structure(base)["tables"][0]["rows"]
                self.assertEqual(legacy,[["",""],["Office","Open"],["Closed",""]])
                projected=self.render(html,'{"gfm-headerless-tables":true,"gfm-table-spans":true}',whole)
                self.assertEqual(markdown_structure(projected)["tables"][0]["rows"],
                    [["",""],["Office","Open"],["","Closed"]])

    def test_pipe_content_in_real_gfm(self):
        html="<table><tr><th>Input</th><th>Meaning</th></tr>" \
             "<tr><td><code>a|b</code></td><td>Union</td></tr>" \
             "<tr><td><code>path\\|value</code></td><td>Slash</td></tr>" \
             "<tr><td><a href='/route?a=x|y'>Link</a></td><td>Destination</td></tr></table>"
        rows=markdown_structure(self.render(html))["tables"][0]["rows"]
        self.assertEqual(rows,[["Input","Meaning"],["a|b","Union"],
            ["path\\|value","Slash"],["Link","Destination"]])

    def test_preserve_join_controls_option(self):
        html="<p>می\u200cرود \U0001f469\u200d\U0001f4bb\u202e</p>"
        base=self.render(html)
        protected=self.render(html,'{"preserve-join-controls":true}')
        self.assertNotIn("\u200c",base); self.assertNotIn("\u200d",base)
        self.assertIn("می\u200cرود",protected)
        self.assertIn("\U0001f469\u200d\U0001f4bb",protected)
        self.assertNotIn("\u202e",protected)

if __name__=="__main__":unittest.main()
