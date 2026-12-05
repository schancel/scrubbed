import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from allocator_benchmark import choose_inputs, compare


class AllocationBenchmarkTests(unittest.TestCase):
    def test_manifest_selection_uses_only_dev_and_deduplicates_paths(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            (root / "small.html").write_bytes(b"<p>fixture</p>")
            (root / "large.html").write_bytes(b"x" * 25000)
            manifest = root / "cases.json"
            manifest.write_text(json.dumps([
                {"split": "dev", "path": "small.html"},
                {"split": "dev", "path": "small.html"},
                {"split": "dev", "path": "large.html"},
            ]))
            paths, counts = choose_inputs(manifest, 2)
            self.assertEqual(set(paths), {root / "small.html", root / "large.html"})
            self.assertEqual(counts, [1, 1, 0, 0, 0])
            self.assertEqual(paths, choose_inputs(manifest, 2)[0])
            manifest.write_text(json.dumps([{"split": "heldout", "path": "secret"}]))
            with self.assertRaisesRegex(ValueError, "development"):
                choose_inputs(manifest, 1)

    def test_output_mismatch_aborts_aggregation(self):
        def row(_binary, mode, workers, documents, _inputs):
            return {"mode": mode, "valid": 1, "invalid": 0,
                    "digest": 2 if mode == "arena" else 1}
        with patch("allocator_benchmark.run", row):
            with self.assertRaisesRegex(RuntimeError, "parity"):
                compare(Path("probe"), [], 1, 1, 1)


if __name__ == "__main__":
    unittest.main()
