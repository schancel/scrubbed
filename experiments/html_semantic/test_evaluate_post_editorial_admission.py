"""The worker-side evaluator cannot inspect fresh validation/final cells."""
import json
from pathlib import Path
import unittest
from tempfile import TemporaryDirectory
import evaluate_post_editorial_dev as registered
import evaluate_post_editorial_probe as standalone


class Admission(unittest.TestCase):
    def test_reject_final_even_with_historical_override(self):
        with TemporaryDirectory() as directory:
            manifest = Path(directory) / "manifest.json"
            manifest.write_text(json.dumps([{"partition": "final", "split": "dev"}]))
            with self.assertRaisesRegex(ValueError, "refusing final"):
                list(registered.evaluate(manifest, Path("/nonexistent"), "bad", {}, True))
            with self.assertRaisesRegex(ValueError, "refusing final"):
                list(standalone.evaluate(manifest, Path("/nonexistent"), "bad", [], historical=True))

    def test_reject_fresh_validation_prior_to_any_body_reads(self):
        with TemporaryDirectory() as directory:
            manifest = Path(directory) / "manifest.json"
            manifest.write_text(json.dumps([{"partition": "validation", "split": "validation"}]))
            with self.assertRaisesRegex(ValueError, "corpus coordinator"):
                list(registered.evaluate(manifest, Path("/nonexistent"), "bad", {}))
            with self.assertRaisesRegex(ValueError, "corpus coordinator"):
                list(standalone.evaluate(manifest, Path("/nonexistent"), "bad", []))
            with self.assertRaisesRegex(ValueError, "corpus coordinator"):
                list(registered.evaluate(manifest, Path("/nonexistent"), "bad", {}, True))
            with self.assertRaisesRegex(ValueError, "corpus coordinator"):
                list(standalone.evaluate(manifest, Path("/nonexistent"), "bad", [], historical=True))
