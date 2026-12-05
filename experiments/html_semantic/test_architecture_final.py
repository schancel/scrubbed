import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from run_architecture_final import admit, validate_plan, verify_smoke_outputs, FROZEN, BLIND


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

    def test_output_limit_cannot_pass_preflight(self):
        mode={'route':'ownership','options':{}}
        empty={'status':'outputLimit','documents':[]}
        with self.assertRaises(ValueError):
            verify_smoke_outputs(mode,empty,empty,'payload','article')
        article={'status':'emitted','documents':[{'type':'article','text':'article','metadata':{'title':'Wooden toy library'}}]}
        with self.assertRaises(ValueError):
            verify_smoke_outputs(mode,article,empty,'payload','article')

    def test_missing_enabled_section_cannot_pass(self):
        article={'status':'emitted','documents':[{'type':'article','text':'article','metadata':{'title':'Wooden toy library'}}]}
        thread={'status':'emitted','documents':[{'type':'forum','replies':[{'id':'post'}]}]}
        with self.assertRaises(ValueError):
            verify_smoke_outputs({'route':'ownership','options':{'include-region-evidence':True}},article,thread,'payload','article')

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
