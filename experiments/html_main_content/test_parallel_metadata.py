import json
from pathlib import Path
import tempfile
import unittest
from evaluate_parallel_metadata import evaluate, metrics, normalized_gold_date


class TestMetadataMetrics(unittest.TestCase):
    def test_strict_and_semantic_distinct(self):
        row = {"parse": "ok", "publish_date": "2024-03-08", "author": "Name"}
        case = {"language": "en", "metadata": {"publish_date": "8 March 2024", "author": "NAME",
                                                "modified_date": None}}
        score = metrics(case, row)
        self.assertEqual(score["publish_date_strict_exact"], 0)
        self.assertEqual(score["publish_date_semantic_exact"], 1)
        self.assertEqual(score["author_strict_exact"], 0)
        self.assertEqual(score["author_text_normalized_exact"], 1)
        self.assertEqual(score["modified_date_known"], 0)

    def test_unknown_calendar_and_ambiguous_dates_excluded(self):
        case = {"language": "en", "metadata": {"publish_date": "01/02/2024", "title": "A"}}
        score = metrics(case, {"parse": "failed"})
        self.assertEqual(score["publish_date_known"], 1)
        self.assertEqual(score["publish_date_semantic_known"], 0)
        self.assertEqual(score["title_emitted"], 0)

    def test_complete_timestamp_and_declared_language_labels(self):
        self.assertEqual(normalized_gold_date("2024-02-29T23:59:00-08:00", "en"), "2024-02-29")
        self.assertIsNone(normalized_gold_date("2024-02-29T24:00:00Z", "en"))
        self.assertIsNone(normalized_gold_date("2024-02-29T23:00:00+09:60", "en"))
        self.assertIsNone(normalized_gold_date("2024-02-29T23:00:00Z event", "en"))
        self.assertEqual(normalized_gold_date("发布时间：2024年2月29日 09:10", "zh-CN"), "2024-02-29")
        self.assertIsNone(normalized_gold_date("2024年2月30日 09:10", "zh-CN"))
        out=metrics({"metadata":{"language":"fa"},"language":"ar"}, {"declared_language":"fa"})
        self.assertEqual(out["declared_language_strict_exact"],1)

    def test_refuses_final_and_unknown_legacy_holdout(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "manifest.json"
            for tag in ("final", "heldout"):
                path.write_text(json.dumps([{"split": tag, "path": "absent"}]))
                with self.assertRaisesRegex(ValueError, "only development"):
                    evaluate(path, Path("absent"))


if __name__ == "__main__":
    unittest.main()
