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
            self.assertEqual(len(list(root.glob('*.json'))),1)
            self.assertEqual(json.loads(next(root.glob('*.json')).read_bytes())['input_seals'],['first'])

    def test_all_new_dependencies_match_released_full_profile(self):
        self.assertEqual(len(DEPENDENCIES),8)
        for dependencies in DEPENDENCIES.values():
            self.assertTrue(set(dependencies)<=set(FULL))

if __name__=='__main__':unittest.main()
