import tempfile
from pathlib import Path
import unittest
from evaluate_splits import evaluate_page

class SplitMetrics(unittest.TestCase):
    def test_missing_and_unknown(self):
        with tempfile.TemporaryDirectory() as d:
            root=Path(d);(root/"gold").write_text("Editorial words")
            expected=[{"type":"article","gold":"gold","required":["Editorial"],"forbidden":["reply"]},
                      {"type":"discussion","required":["reply"],"forbidden":["Editorial"]}]
            result={"documents":[{"type":"article","text":"Editorial words"}]}
            m=evaluate_page({"documents":expected},result,root)
            self.assertEqual(m["matching_document_types"],1)
            self.assertEqual(m["article_f1_sum"],1)
            self.assertEqual(m["discussion_required_correct"],0)
            self.assertEqual(m["discussion_forbidden_correct"],0)
            unknown=evaluate_page({},result,root)
            self.assertNotIn("expected_documents",unknown)

    def test_reply_topology(self):
        rows=[{"id":"x","parent_id":None,"author":"A"},{"id":"y","parent_id":"x","author":"B"}]
        candidate=[{"id":"1","parent_id":None,"author":"A"},{"id":"2","parent_id":"1","author":"B"}]
        m=evaluate_page({"documents":[{"type":"discussion","replies":rows}]},
                        {"documents":[{"type":"discussion","replies":candidate}]},Path("."))
        self.assertEqual(m["reply_topology_exact"],1)
        self.assertEqual(m["reply_author_exact"],2)
        candidate[1]["parent_id"]=None
        self.assertEqual(evaluate_page({"documents":[{"type":"discussion","replies":rows}]},
            {"documents":[{"type":"discussion","replies":candidate}]},Path("."))["reply_topology_exact"],0)
if __name__=="__main__":unittest.main()
