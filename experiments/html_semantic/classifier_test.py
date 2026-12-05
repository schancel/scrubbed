"""Offline unit checks; run with classifier experiment's pinned dependencies."""
import unittest
import tempfile
from pathlib import Path
import json
import numpy as np
from classifier_train import PRIMARY, PRESENCE, manifest, metrics, rule, train_presence
from classifier_export import export

class ClassifierTests(unittest.TestCase):
    def test_manifest_partition_and_label(self):
        with tempfile.TemporaryDirectory() as directory:
            p=Path(directory)/"manifest.json"
            p.write_text(json.dumps([{"partition":"validation","page_type":"article"}]))
            self.assertEqual(len(manifest(p,"validation")),1)
            with self.assertRaises(ValueError):
                manifest(p,"dev")
            p.write_text(json.dumps([{"partition":"dev","page_type":"invented"}]))
            with self.assertRaises(ValueError):
                manifest(p,"dev")

    def test_unknown_is_not_negative(self):
        rows=[]
        for i in range(25):
            rows.append(({"registrable_domain":f"example{i}.invalid",
                          "presence":{"article":True,"discussion":None}},np.zeros(48)))
        heads=train_presence(rows)
        self.assertEqual(heads["article"],{"status":"unsupported","positive":25,"negative":0})
        self.assertEqual(heads["discussion"],{"status":"unsupported","positive":0,"negative":0})

    def test_reliability_bins_include_all_decimal_boundaries(self):
        score=np.zeros((11,7))
        score[:,0]=[i / 10 for i in range(11)]
        bins=metrics(np.zeros(11,dtype=int),score,0)["reliability_bins"]
        self.assertEqual([b["count"] for b in bins],[1]*9+[2])
        self.assertEqual(sum(b["count"] for b in bins),11)

    def test_rule_abstention(self):
        x=np.zeros((2,48));x[1,42]=1
        y=np.array([0,0])
        score=rule(x)
        self.assertEqual(metrics(y,score,0)["coverage"],.5)

    def test_presence_export_omits_untrained_parameters(self):
        n=48
        model={"schema":"v1","threshold":.5,"primary_labels":PRIMARY,"presence_labels":PRESENCE,
            "model":{"kind":"logistic","classes":list(range(7)),"mean":[0]*n,"scale":[1]*n,
                     "coef":[[0]*n]*7,"intercept":[0]*7},
            "presence":{label:{"status":"unsupported"} for label in PRESENCE}}
        d=export(model,"fixture")
        self.assertIn("immutable double[0] presenceCoefficients = [];",d)
        self.assertIn("immutable int[9] presenceOffsets",d)

if __name__=="__main__":unittest.main()
