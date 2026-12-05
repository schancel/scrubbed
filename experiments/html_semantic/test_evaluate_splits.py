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
    def test_missing_replies_count_against_metadata(self):
        rows=[{"id":"x","author":"A","timestamp":"2026-01-01","text":"First reply"}]
        m=evaluate_page({"documents":[{"type":"discussion","replies":rows}]},
                        {"documents":[]},Path("."))
        self.assertEqual(m["reply_author_expected"],1)
        self.assertEqual(m["reply_timestamp_expected"],1)
        self.assertEqual(m["reply_author_exact"],0)
        self.assertEqual(m["reply_text_f1_sum"],0)
        self.assertEqual(m["reply_topology_exact"],0)
        empty=evaluate_page({"documents":[{"type":"discussion","replies":[]}]},
                            {"documents":[]},Path("."))
        self.assertEqual(empty["reply_count_exact"],0)
        self.assertEqual(empty["reply_topology_exact"],0)

    def test_additional_visible_channel_retains_raw(self):
        with tempfile.TemporaryDirectory() as d:
            root=Path(d);(root/"gold").write_text("Headline link")
            case={"documents":[{"type":"article","gold":"gold","required":["Headline link"]}]}
            row={"documents":[{"type":"article","text":"Headline [link](extra URL)"}]}
            m=evaluate_page(case,row,root,lambda text:"Headline link")
            self.assertLess(m["article_f1_sum"],1)
            self.assertEqual(m["article_visible_f1_sum"],1)
            self.assertEqual(m["article_visible_required_correct"],1)

    def test_forum_annotation_alias_is_explicit(self):
        target={"documents":[{"type":"discussion"}],"page_type":"forum"}
        actual={"documents":[{"type":"forum","text":"Forum thread"}]}
        m=evaluate_page(target,actual,Path("."))
        self.assertEqual(m["matching_document_types"],1)
        self.assertEqual(m["emitted_type:forum"],1)
        target["page_type"]="article"
        self.assertEqual(evaluate_page(target,actual,Path("."))["matching_document_types"],0)

    def test_invalid_parent_reference(self):
        rows=[{"id":"x"},{"id":"y","parent_id":"x"}]
        for bad in ([{"id":"1","parent_id":"2"},{"id":"2"}],
                    [{"id":"1","parent_id":"1"},{"id":"2"}],
                    [{"id":"1"},{"id":"1"}],
                    [{"id":"1"},{"id":"2","parent_id":"missing"}]):
            m=evaluate_page({"documents":[{"type":"discussion","replies":rows}]},
                            {"documents":[{"type":"discussion","replies":bad}]},Path("."))
            self.assertEqual(m["reply_topology_invalid"],1)
            self.assertEqual(m["reply_topology_exact"],0)

if __name__=="__main__":unittest.main()
