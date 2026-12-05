import json
from pathlib import Path
from types import SimpleNamespace
import unittest
from unittest.mock import patch
from evaluate_frozen_classifier import run

class FrozenClassifierTests(unittest.TestCase):
    def test_raw_calibration_and_failed_presence_denominator(self):
        cases=[{"path":"a","page_type":"article","presence":{"article":True}},
               {"path":"b","page_type":"article","presence":{"article":True}},
               {"path":"c","page_type":None,"presence":{"discussion":False}}]
        feats=[{"status":"ok","features":[0.]*48},
               {"status":"parse_failed"},{"status":"parse_failed"}]
        prediction={"primary":-1,"scores":[.20,.15,.15,.15,.15,.1,.1],
                    "elapsed_ns":200,"presence":[0.]*9,"presenceKnown":[0]*9}
        proc=lambda rows:SimpleNamespace(stdout="\n".join(map(json.dumps,rows))+"\n")
        with patch("evaluate_frozen_classifier.subprocess.run",side_effect=[proc(feats),proc([prediction])]):
            result=next(r for r in run(cases,Path("."),"feature","classifier") if r["group"]=="all")
        self.assertEqual(result["primary_correct"],0)
        self.assertEqual(result["primary_selected"],0)
        self.assertEqual(result["raw_top_correct"],1)
        self.assertEqual(result["calibration:2:correct"],1)
        self.assertEqual(result["presence:article:explicit_labels"],2)
        self.assertEqual(result["presence:article:parsed_explicit_labels"],1)
        self.assertEqual(result["presence:article:supported"],0)
        self.assertEqual(result["presence:discussion:explicit_labels"],1)

if __name__=="__main__":unittest.main()
