"""Synthetic audit regressions; no corpus or native binaries required."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import paired_resources


TOOLS = [
    ("baseline", "baseline-timed", "baseline-content"),
    ("candidate", "candidate-timed", "candidate-content"),
]


class PairedResourceTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

    def cases(self, sizes):
        rows = []
        for idx, size in enumerate(sizes):
            path = self.root / f"{idx}.html"
            with path.open("wb") as stream:
                stream.truncate(size)
            rows.append({"path": path.name, "split": "dev"})
        return rows

    def test_alternates_tool_order_across_batches_and_repeats(self):
        rows = self.cases([1] * 33)
        calls = []

        def fake_probe(command, paths):
            calls.append((command[0], len(paths)))
            if command[0].endswith("-timed"):
                return [{"status": "selected", "elapsed_us": 10,
                         "output_bytes": 4} for _ in paths], 0
            return [{"status": "selected", "text": "text"}
                    for _ in paths], 0

        with patch.object(paired_resources, "probe", fake_probe):
            results = list(paired_resources.audit(rows, self.root, TOOLS, 2))

        expected = []
        for order, length in [
                (TOOLS, 32), (TOOLS[::-1], 1),
                (TOOLS[::-1], 32), (TOOLS, 1)]:
            for _, timed, content in order:
                expected += [(timed, length), (content, length)]
        self.assertEqual(calls, expected)
        for result in results:
            self.assertEqual(result["documents"], 33)
            self.assertEqual(result["observations"], 66)
            self.assertEqual(result["repeat_comparisons"], 33)
            self.assertEqual(result["identical_repeats"], 33)

    def test_size_boundaries_latency_and_independent_agreement_counters(self):
        rows = self.cases([65535, 65536, 1048575, 1048576])
        repeats = {name: 0 for _, timed, content in TOOLS
                   for name in (timed, content)}
        # Non-ASCII text verifies byte agreement rather than character count.
        private_text = "秘密"

        def fake_probe(command, paths):
            name = command[0]
            repeat = repeats[name]
            repeats[name] += 1
            candidate = name.startswith("candidate-")
            result = []
            for path in paths:
                idx = int(path.stem)
                if name.endswith("-timed"):
                    result.append({
                        "status": "parse_failed" if candidate and repeat == 1 and idx == 1
                                  else "selected",
                        "elapsed_us": [10, 20, 30, 40][idx] - (5 if candidate else 0),
                        # One isolated byte-count mismatch on candidate.
                        "output_bytes": 5 if candidate and repeat == 1 and idx == 2 else 6,
                    })
                else:
                    # A same-length text change must still fail determinism.
                    text = "秘密" if not (candidate and repeat == 1 and idx == 0) else "公開"
                    result.append({"status": "selected", "text": text})
            return result, 0

        with patch.object(paired_resources, "probe", fake_probe):
            reports = list(paired_resources.audit(rows, self.root, TOOLS, 3))
        data = {(r["version"], r["group"]): r for r in reports}
        baseline = data["baseline", "all"]
        candidate = data["candidate", "all"]

        for row in (baseline, candidate):
            self.assertEqual(row["documents"], 4)
            self.assertEqual(row["observations"], 12)
            self.assertEqual(row["repeat_comparisons"], 8)
        self.assertEqual(baseline["p50_us"], 25)
        self.assertEqual(baseline["p95_us"], 40)
        self.assertEqual(baseline["attempts_per_second"], 40000)
        self.assertEqual(candidate["p50_us"], 20)
        self.assertEqual(candidate["p95_us"], 35)
        self.assertEqual(candidate["attempts_per_second"], 50000)
        self.assertEqual(baseline["identical_repeats"], 8)
        self.assertEqual(candidate["identical_repeats"], 7)
        self.assertEqual(baseline["bytes_agree"], 12)
        self.assertEqual(candidate["bytes_agree"], 11)
        self.assertEqual(baseline["status_agrees"], 12)
        self.assertEqual(candidate["status_agrees"], 11)
        self.assertEqual(candidate["parse_failed"], 1)

        for key, pages, p95 in [("<64KiB", 1, 10), ("<1MiB", 2, 30),
                                (">=1MiB", 1, 40)]:
            row = data["baseline", key]
            self.assertEqual(row["documents"], pages)
            self.assertEqual(row["observations"], pages * 3)
            self.assertEqual(row["p95_us"], p95)
        self.assertNotIn(private_text, json.dumps(reports, ensure_ascii=False))
        self.assertNotIn(str(self.root), json.dumps(reports))

    def test_zero_elapsed_rejections_have_no_measurable_throughput(self):
        rows = self.cases([1048576, 1050000])

        def fake_probe(command, paths):
            if command[0].endswith("-timed"):
                return [{"status": "parse_failed", "elapsed_us": 0,
                         "output_bytes": 0} for _ in paths], 0
            return [{"status": "parse_failed", "text": ""}
                    for _ in paths], 0

        with patch.object(paired_resources, "probe", fake_probe):
            reports = list(paired_resources.audit(rows, self.root, TOOLS, 2))
        for row in reports:
            self.assertEqual(row["p50_us"], 0)
            self.assertEqual(row["p95_us"], 0)
            self.assertEqual(row["parse_failed"], 4)
            self.assertIsNone(row["attempts_per_second"])
            self.assertEqual(row["bytes_agree"], 4)
            self.assertEqual(row["status_agrees"], 4)
            self.assertEqual(row["repeat_comparisons"], 2)
            self.assertEqual(row["identical_repeats"], 2)

    def test_cli_rejects_empty_split_and_invalid_repetitions(self):
        manifest = self.root / "manifest.json"
        manifest.write_text(json.dumps(self.cases([1])))
        command = [
            sys.executable, str(Path(paired_resources.__file__)), str(manifest),
            "--baseline", "baseline-timed", "baseline-content",
            "--candidate", "candidate-timed", "candidate-content",
        ]
        for args, error in [
                (["--split", "heldout"], "empty split"),
                (["--split", "dev", "--repetitions", "1"], "repetitions must be 2..10")]:
            with self.subTest(args=args):
                result = subprocess.run(command + args, capture_output=True,
                                        text=True, timeout=30)
                self.assertEqual(result.returncode, 2)
                self.assertIn(error, result.stderr)
                self.assertEqual(result.stdout, "")


if __name__ == "__main__":
    unittest.main()
