import hashlib
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from run_followup_final import article_primary, article_metrics, aggregate_article, block_retention, evaluate_once, paired_article, verify_mixed, admit_final, read_sealed_manifest
from collections import Counter
from run_followup_validation import validation_cases


class FollowupFinalTest(unittest.TestCase):
    def test_discussion_is_not_editorial_fallback(self):
        primary,extra=article_primary({'documents':[{'type':'forum','text':'body'}, {'type':'discussion','text':'other'}]})
        self.assertEqual((primary,extra),({},0))
        primary,extra=article_primary({'documents':[{'type':'other','selection':'compatibility-fallback','text':'editorial'}, {'type':'discussion','text':'reader'}]})
        self.assertEqual(primary['text'],'editorial')
        self.assertEqual(extra,0)

    def test_ordered_block_coverage(self):
        m=block_retention('A substantive opening paragraph\nMiddle details\nFinal conclusion',
                          [Counter(['middle','details']),Counter(['a','substantive','opening','paragraph']),Counter(['final','conclusion'])])
        self.assertEqual(m['retained_blocks'],3)
        self.assertEqual(m['ordered_retained_blocks'],2)
        self.assertEqual(m['middle_ordered_retained_blocks'],0)

    def test_structure_and_metadata_only_labelled(self):
        with TemporaryDirectory() as d:
            root=Path(d); (root/'gold.txt').write_text('Heading\nA paragraph of editorial content\nCaption')
            (root/'page.html').write_text('<html><body><article><h2>Heading</h2><p>A paragraph of editorial content</p><figure><img src="1.png"><figcaption>Caption</figcaption></figure></article></body></html>')
            c={'path':'page.html','metadata':{'title':'Heading','author':None}}
            t={'gold':'gold.txt','source_xpaths':['/html/body/article']}
            r={'documents':[{'type':'article','text':'## Heading\n\nA paragraph of editorial content\n\n![Caption](1.png)\n\nCaption','metadata':{'title':'Heading','author':'Unknown gold'}}]}
            metrics=article_metrics(c,r,root,t)
            self.assertEqual(metrics['metadata_expected:title'],1)
            self.assertEqual(metrics['metadata_exact:title'],1)
            self.assertEqual(metrics['metadata_expected:author'],0)
            self.assertEqual(metrics['structure_gold:heading'],1)
            self.assertEqual(metrics['structure_count_overlap:heading'],1)
            self.assertEqual(metrics['structure_count_overlap:caption'],1)

    def test_four_ablation_invocations_same_cases(self):
        with TemporaryDirectory() as d:
            root=Path(d);(root/'html').write_text('<p>Editorial text!</p>');(root/'gold').write_text('Editorial text!')
            c={'path':'html','gold':'gold','sha256':hashlib.sha256((root/'html').read_bytes()).hexdigest(),'reference_sha256':hashlib.sha256((root/'gold').read_bytes()).hexdigest(),'registrable_domain':'example.org','page_type':'article','language':'en'}
            names=['legacy','article-only','discussion-only','combined']; bins={x:x for x in names}
            with patch('run_followup_final.private_probe') as native:
                native.return_value=([{'documents':[{'type':'article','text':'Editorial text!'}]}],.1)
                report=list(evaluate_once([c],root,bins))
                self.assertEqual(native.call_count,4)
                self.assertEqual([call.args[0][1] for call in native.call_args_list],['article','article','discussion','discussion'])
                self.assertTrue(all(call.args[1]==[root/'html'] for call in native.call_args_list))
                primary=[r for r in report if r.get('group')=='all' and 'tool' in r]
                self.assertEqual(len(primary),4)
                self.assertTrue(all(r['macro_f1']==1 for r in primary))

    def test_admission_key_independent_of_copy_paths(self):
        with TemporaryDirectory() as d:
            root=Path(d); frozen={'input_seals':['a','b'],'commits':['x']}
            admit_final(frozen,root)
            with self.assertRaises(FileExistsError):admit_final({**frozen,'different_copy_path':True},root)

    def test_parsed_sealed_manifest_bytes_not_unchecked_reread(self):
        with TemporaryDirectory() as d:
            manifest=Path(d)/'manifest'; manifest.write_text('[1]')
            seal=hashlib.sha256(manifest.read_bytes()).hexdigest()
            self.assertEqual(read_sealed_manifest(manifest,seal),[1])
            manifest.write_text('[2]')
            with self.assertRaises(ValueError):read_sealed_manifest(manifest,seal)

    def test_validation_rejects_final_even_with_matching_manifest_hash(self):
        with TemporaryDirectory() as d:
            root=Path(d).resolve();manifest=root/'manifest';manifest.write_text(json.dumps([{'partition':'final'}]))
            digest=hashlib.sha256(manifest.read_bytes()).hexdigest()
            with self.assertRaises(ValueError):validation_cases(manifest,False,root,digest)

    def test_verified_mixed_requires_bytes(self):
        with TemporaryDirectory() as d:
            root=Path(d); h=root/'page.html';g=root/'gold.txt';h.write_text('<p>body</p>');g.write_text('body')
            sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
            row={'partition':'final','discussion_scope':'complete-visible-capture','registrable_domain':'example.org','publisher_family':'example.org','path':'page.html','sha256':sha(h),'documents':[{'gold':'gold.txt','reference_sha256':sha(g)}]}
            m=root/'manifest.json';m.write_text(json.dumps([row]));self.assertEqual(verify_mixed(m,sha(m))['rows'],1)
            g.write_text('changed body')
            with self.assertRaises(ValueError):verify_mixed(m,sha(m))

if __name__=='__main__':unittest.main()
