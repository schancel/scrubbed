"""Synthetic CLI regressions; no benchmark data or extractor required."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


SCRIPT = Path(__file__).with_name("paired_quality.py")


class PairedQualityTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

    def fixture(self, rows):
        manifest = []
        outputs = {"baseline": {}, "candidate": {}}
        for i, (domain, language, gold, base, cand) in enumerate(rows):
            stem = str(i)
            html = stem + ".html"
            ref = stem + ".gold"
            (self.root / html).write_text("")
            (self.root / ref).write_text(gold)
            manifest.append({
                "path": html, "gold": ref, "split": "dev",
                "registrable_domain": domain, "language": language,
                "dataset": "synthetic",
            })
            outputs["baseline"][stem] = base
            outputs["candidate"][stem] = cand
        (self.root / "manifest.json").write_text(json.dumps(manifest))
        # Probes stand in for extraction, returning one JSON line per argument.
        for name, values in outputs.items():
            path = self.root / name
            path.write_text(
                f"#!{sys.executable}\n"
                "import json, pathlib, sys\n"
                f"values={values!r}\n"
                "for p in sys.argv[1:]:\n"
                "    print(json.dumps({'text': values[pathlib.Path(p).stem],"
                " 'status': 'selected'}))\n"
            )
            path.chmod(0o700)

    def run_cli(self, split="dev", replicates=100):
        return subprocess.run([
            sys.executable, str(SCRIPT), str(self.root / "manifest.json"),
            str(self.root / "baseline"), str(self.root / "candidate"),
            "--split", split, "--replicates", str(replicates),
        ], capture_output=True, text=True, timeout=30)

    def test_empty_split_fails_explicitly(self):
        self.fixture([("a.example", "en", "one", "", "one")])
        result = self.run_cli(split="heldout")
        self.assertEqual(result.returncode, 2)
        self.assertIn("selected split is empty", result.stderr)
        self.assertEqual(result.stdout, "")

    def test_single_domain_has_no_inferential_interval(self):
        self.fixture([
            ("a.example", "en", "one", "", "one"),
            ("a.example", "en", "two", "two", "two"),
        ])
        result = self.run_cli()
        self.assertEqual(result.returncode, 0, result.stderr)
        for row in map(json.loads, result.stdout.splitlines()):
            self.assertEqual(row["pages"], 2)
            self.assertEqual(row["domains"], 1)
            self.assertAlmostEqual(row["delta_macro_f1"], 0.5)
            self.assertIsNone(row["cluster_bootstrap_95"])

    def test_unequal_clusters_page_weighted_and_inclusive_quantiles(self):
        self.fixture([
            ("a.example", "en", "one", "", "one"),
            ("a.example", "en", "two", "two", "two"),
            ("b.example", "en", "one", "one", ""),
            ("c.example", "en", "one", "one", "one"),
            ("d.example", "en", "one", "", "one"),
            ("e.example", "en", "a b c d e", "", "a x y z w"),
            ("f.example", "en", "one two", "one three", ""),
        ])
        result = self.run_cli()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, self.run_cli().stdout)
        row = next(r for r in map(json.loads, result.stdout.splitlines())
                   if r["group"] == "all")
        self.assertEqual(row["pages"], 7)
        self.assertEqual(row["domains"], 6)
        # Domain deltas/counts are (1,2), (-1,1), (0,1), (1,1),
        # (0.2,1), (-0.5,1). Fixed seed/100 draws yield interpolated
        # inclusive bounds below, not the old order-statistic endpoints.
        self.assertAlmostEqual(row["delta_macro_f1"], 0.1)
        self.assertAlmostEqual(row["cluster_bootstrap_95"][0], -0.3883928571428571)
        self.assertAlmostEqual(row["cluster_bootstrap_95"][1], 0.5565625)

    def test_missing_domains_are_separate_record_clusters(self):
        self.fixture([
            (None, None, "one", "", "one"),
            (None, None, "", "", "extraneous"),
        ])
        result = self.run_cli()
        self.assertEqual(result.returncode, 0, result.stderr)
        row = next(r for r in map(json.loads, result.stdout.splitlines())
                   if r["group"] == "all")
        self.assertEqual(row["pages"], 2)
        self.assertEqual(row["domains"], 2)
        self.assertAlmostEqual(row["delta_macro_f1"], 0.5)
        self.assertIsNotNone(row["cluster_bootstrap_95"])

    def test_invalid_replicates_rejected(self):
        self.fixture([("a.example", "en", "one", "", "one")])
        result = self.run_cli(replicates=99)
        self.assertEqual(result.returncode, 2)
        self.assertIn("replicates must be 100..10000", result.stderr)


if __name__ == "__main__":
    unittest.main()
