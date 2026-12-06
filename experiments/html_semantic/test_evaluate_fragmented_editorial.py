import hashlib
import json
from pathlib import Path
import tempfile
import unittest

from evaluate_fragmented_editorial import evaluate, join_neutral, source_metrics


class FragmentEvaluationTests(unittest.TestCase):
    def test_refuses_final_partition_before_probe(self):
        with tempfile.TemporaryDirectory() as tmp:
            manifest = Path(tmp) / "manifest.json"
            manifest.write_text(json.dumps([{"partition": "final"}]))
            with self.assertRaisesRegex(ValueError, "refusing final"):
                next(evaluate(manifest, Path("/unreachable"), "test", ["baseline"]))

    def test_refuses_consumed_original_final(self):
        with tempfile.TemporaryDirectory() as tmp:
            manifest = Path(tmp) / "manifest.json"
            manifest.write_text(json.dumps([{"split": "heldout", "original_split": "heldout"}]))
            with self.assertRaisesRegex(ValueError, "refusing final"):
                next(evaluate(manifest, Path("/unreachable"), "test", ["baseline"]))

    def test_neutral_join_score_is_secondary_only(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            gold = "این می‌رود و می‍آید."
            (root / "gold.txt").write_text(gold)
            normalized = join_neutral(gold)
            metrics = source_metrics({"gold": "gold.txt"}, {"text": normalized}, root)
            self.assertLess(metrics["f1_sum"], 1)
            self.assertEqual(metrics["join_neutral_f1_sum"], 1)
            self.assertEqual(source_metrics({"gold": "gold.txt"}, {"text": gold}, root)["f1_sum"], 1)

    def test_verify_source_hash_before_probe(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            (root/"source.html").write_text("<p>different</p>")
            (root/"gold.txt").write_text("reference")
            manifest=root/"manifest.json"
            manifest.write_text(json.dumps([{"partition":"dev","path":"source.html",
                "gold":"gold.txt","sha256":hashlib.sha256(b"old").hexdigest()}]))
            with self.assertRaisesRegex(ValueError, "source bytes changed"):
                next(evaluate(manifest,Path("/unreachable"),"test",["baseline"]))
