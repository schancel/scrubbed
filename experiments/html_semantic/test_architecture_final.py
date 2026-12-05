import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from run_architecture_final import admit, validate_plan, validation_cohorts, FROZEN, BLIND


class FinalProtocolTests(unittest.TestCase):
    def test_ablation_only_enabled_flags(self):
        candidate='a'*40
        with patch('run_architecture_final.pin', return_value=candidate), patch('run_architecture_final.git'):
            modes=validate_plan({'candidate_commit':candidate,'enabled_flags':['include-region-evidence']})
            self.assertEqual(modes['combined']['options'],{'include-region-evidence':True})
            self.assertEqual(modes['projection-only']['options'],modes['combined']['options'])
            self.assertEqual(modes['discussion-only']['options'],{})
            self.assertEqual(modes['combined-default']['options'],{})
            with self.assertRaises(ValueError):
                validate_plan({'candidate_commit':candidate,'enabled_flags':['max-html-bytes']})
            with self.assertRaises(ValueError):
                validate_plan({'candidate_commit':candidate,'enabled_flags':['include-region-evidence']*2})

    def test_partition_seals_disjoint(self):
        self.assertFalse({x[1] for x in FROZEN.values()} & {x[1] for x in BLIND.values()})
        self.assertEqual(len(FROZEN),3)
        self.assertEqual(len(BLIND),4)

    def test_admission_is_canonical_and_exclusive(self):
        with tempfile.TemporaryDirectory() as temp:
            p=Path(temp)
            admit({'input_seals':['z','a']},p)
            with self.assertRaises(FileExistsError):
                admit({'input_seals':['a','z']},p)

if __name__=='__main__':unittest.main()
