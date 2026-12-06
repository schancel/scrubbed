import json
import tempfile
import unittest
from pathlib import Path
from run_post_release_final import admit_once, FULL, DEPENDENCIES


class PostReleasePlan(unittest.TestCase):
    def test_admission_raw_identity_independent_of_label_version(self):
        with tempfile.TemporaryDirectory() as d:
            root=Path(d)
            c={'one':{'cases':[{'sha256':'abc'},{'sha256':'def'}]}}
            admit_once({'input_seals':['first']}, c, root)
            with self.assertRaises(FileExistsError):
                admit_once({'input_seals':['relabeled']}, {'new':{'cases':list(reversed(c['one']['cases']))}}, root)
            for hashes in (['abc'],['x','def','y']):
                with self.assertRaises(FileExistsError):
                    admit_once({'input_seals':['partial']},{'different':{'cases':[{'sha256':x} for x in hashes]}},root)
            self.assertEqual(len(list(root.glob('*.json'))),1)
            self.assertEqual(json.loads(next(root.glob('*.json')).read_bytes())['input_seals'],['first'])

    def test_unknown_legacy_marker_fails_closed(self):
        with tempfile.TemporaryDirectory() as d:
            root=Path(d)
            old=root/'old.json';old.write_text('{"source_capture_identity":"legacy"}')
            with self.assertRaises(ValueError):
                admit_once({'input_seals':['new']},{'x':{'cases':[{'sha256':'abc'}]}},root)
            self.assertEqual(old.read_text(),'{"source_capture_identity":"legacy"}')

    def test_all_new_dependencies_match_released_full_profile(self):
        self.assertEqual(len(DEPENDENCIES),8)
        for dependencies in DEPENDENCIES.values():
            self.assertTrue(set(dependencies)<=set(FULL))

if __name__=='__main__':unittest.main()
