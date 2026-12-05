"""Synthetic end-to-end regressions for the comparison CLI; no private corpus."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


SCRIPT = Path(__file__).with_name("compare_corpus.py")


class CompareCorpusTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

    def fixture(self):
        # Empty output, token-empty nonempty output, zero overlap, low-but-
        # nonzero precision, exact threshold, empty reference, both empty,
        # and a full match. Distinct cases make the count definitions explicit.
        rows = [
            ("one", ""),
            ("one", "!!!"),
            ("one", "unrelated"),
            ("one", "one " + "noise " * 10),
            ("one", "one " + "noise " * 9),
            ("", "anything"),
            ("", ""),
            ("one", "one"),
        ]
        manifest, outputs = [], {}
        for i, (gold, extracted) in enumerate(rows):
            stem = str(i)
            html, ref = stem + ".html", stem + ".gold"
            (self.root / html).write_text("")
            (self.root / ref).write_text(gold)
            row = {"path": html, "gold": ref, "split": "dev", "language": "en",
                   "style": "Article", "dataset": "synthetic"}
            if i < 4:
                row.update(registrable_domain="private.example", host="www.private.example")
            elif i < 7:
                row.update(host="host.example")
            manifest.append(row)
            outputs[stem] = extracted
        (self.root / "manifest.json").write_text(json.dumps(manifest))
        self.probe = self.root / "probe"
        self.probe.write_text(
            f"#!{sys.executable}\n"
            "import json, pathlib, sys\n"
            f"outputs={outputs!r}\n"
            "for path in sys.argv[1:]:\n"
            "    text=outputs[pathlib.Path(path).stem]\n"
            "    print(json.dumps({'text':text,'status':'selected'}))\n"
        )
        self.probe.chmod(0o700)

    def run_cli(self, *flags, split="dev"):
        return subprocess.run([
            sys.executable, str(SCRIPT), str(self.root / "manifest.json"),
            "--split", split, "--probe", "fake", str(self.probe), *flags,
        ], capture_output=True, text=True, timeout=30)

    def test_raw_nonempty_failure_counts_and_domain_privacy(self):
        self.fixture()
        result = self.run_cli()
        self.assertEqual(result.returncode, 0, result.stderr)
        rows = {r["group"]: r for r in map(json.loads, result.stdout.splitlines())}
        self.assertFalse(any(key.startswith("domain:") for key in rows))
        self.assertNotIn("private.example", result.stdout)
        overall = rows["all"]
        expected = {"pages": 8, "nonempty": 6, "empty_output": 2,
                    "empty_reference": 2, "zero_overlap_nonempty": 2,
                    "low_precision_nonempty": 3}
        for key, value in expected.items():
            self.assertEqual(overall[key], value, key)
        self.assertEqual(overall["statuses"], {"selected": 8})
        self.assertIn("micro_f1", overall)
        self.assertIn("f1", overall)

        detail = self.run_cli("--by-domain")
        self.assertEqual(detail.returncode, 0, detail.stderr)
        groups = {r["group"]: r for r in map(json.loads, detail.stdout.splitlines())}
        self.assertEqual(groups["domain:private.example"]["pages"], 4)
        self.assertEqual(groups["domain:private.example"]["zero_overlap_nonempty"], 2)
        self.assertEqual(groups["domain:private.example"]["low_precision_nonempty"], 3)
        self.assertEqual(groups["domain:host.example"]["empty_reference"], 2)
        self.assertEqual(groups["domain:host.example"]["low_precision_nonempty"], 0)
        self.assertEqual(groups["domain:unknown"]["pages"], 1)
        self.assertNotIn("domain:www.private.example", groups)
        for key, value in expected.items():
            self.assertEqual(groups["all"][key], value, key)

    def test_empty_split_fails_explicitly(self):
        self.fixture()
        result = self.run_cli(split="heldout")
        self.assertEqual(result.returncode, 2)
        self.assertIn("selected split is empty", result.stderr)
        self.assertEqual(result.stdout, "")


if __name__ == "__main__":
    unittest.main()
