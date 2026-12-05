from pathlib import Path
import unittest
from evaluate_partial_replies import metrics

class PartialReplyTests(unittest.TestCase):
    def test_unknown_is_not_negative_and_missing_known_counts(self):
        expected=[{"id":"a","text":"First message","author":"A","author_known":True,
                   "parent_known":True,"parent_id":None},
                  {"id":"b","text":"Second message","author":"B","author_known":True,
                   "parent_known":True,"parent_id":"a"},
                  {"id":"c","text":"Missing message","timestamp_known":False,
                   "parent_known":False}]
        candidate=[{"id":1,"parent_id":None,"text":"First message","author":"A"},
                   {"id":2,"parent_id":1,"text":"Second message","author":"B"},
                   {"id":3,"parent_id":None,"text":"Unannotated other"}]
        m=metrics({"documents":[{"type":"discussion","replies":expected}]},
                  {"documents":[{"type":"forum","text":"Thread","replies":candidate}]},Path("."))
        self.assertEqual(m["audited_expected_replies"],3)
        self.assertEqual(m["audited_body_exact"],2)
        self.assertEqual(m["author_exact"],2)
        self.assertEqual(m["parent_known"],2)
        self.assertEqual(m["parent_exact"],2)
        self.assertEqual(m["nested_parent_exact"],1)
        self.assertNotIn("timestamp_known",m)

    def test_weak_overlap_does_not_identify_author(self):
        expected=[{"id":"a","text":"One two three four five six","author":"A","author_known":True}]
        actual=[{"id":1,"text":"One unrelated body with different words","author":"A"}]
        m=metrics({"documents":[{"type":"discussion","replies":expected}]},
                  {"documents":[{"type":"discussion","text":"Thread","replies":actual}]},Path("."))
        self.assertEqual(m["audited_body_matched"],1)
        self.assertEqual(m["audited_body_identified"],0)
        self.assertEqual(m["author_exact"],0)
        self.assertEqual(m["author_known"],1)

if __name__=="__main__":unittest.main()
