"""Worker-side auxiliary-card evaluator excludes fresh validation/final."""
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from evaluate_post_detached_card import evaluate


class Admission(unittest.TestCase):
    def test_reject_current_validation_even_with_override(self):
        with TemporaryDirectory() as folder:
            manifest = Path(folder) / "manifest.json"
            manifest.write_text(json.dumps([{"partition": "validation", "split": "validation"}]))
            with self.assertRaisesRegex(ValueError, "corpus coordinator"):
                list(evaluate(manifest, Path("/nonexistent"), "bad", [], historical=True))

    def test_reject_final_even_with_override(self):
        with TemporaryDirectory() as folder:
            manifest = Path(folder) / "manifest.json"
            manifest.write_text(json.dumps([{"partition": "final", "split": "heldout"}]))
            with self.assertRaisesRegex(ValueError, "refusing final"):
                list(evaluate(manifest, Path("/nonexistent"), "bad", [], historical=True))
