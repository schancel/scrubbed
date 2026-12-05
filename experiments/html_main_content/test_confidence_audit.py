"""Synthetic tests for the development-only selector-score audit."""
import hashlib
import json
from pathlib import Path
from subprocess import CompletedProcess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from confidence_audit import audit, margin_bucket, score_bucket


class ConfidenceAuditTests(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.manifest = self.root / "dev.json"
        self.content = self.root / "content-probe"
        self.diagnostic = self.root / "diagnostic-probe"

    def make_manifest(self, splits=("dev",), *, gold="fixture expected words"):
        rows = []
        for i, split in enumerate(splits):
            (self.root / f"{i}.gold").write_text(gold, encoding="utf-8")
            rows.append({"split": split, "path": f"{i}.html", "gold": f"{i}.gold",
                         "language": "en", "style": "Article"})
        self.manifest.write_text(json.dumps(rows), encoding="utf-8")
        return rows

    @staticmethod
    def output(text="fixture expected words", status="selected"):
        return {"status": status, "text": text}

    @staticmethod
    def diagnostic_row(text="fixture expected words", status="selected",
                       selected=500, scores=(500, 450)):
        return {"status": status, "selectedBytes": len(text.encode("utf-8")),
                "selectedScore": selected,
                "candidates": [{"score": s} for s in scores]}

    @staticmethod
    def completed(rows):
        return CompletedProcess([], 0, stdout="".join(json.dumps(row) + "\n" for row in rows),
                                stderr="")

    def run_audit(self, outputs, diagnostics):
        # Exercise the real compare_corpus.probe JSONL/count contract while
        # replacing only actual subprocesses with private-data-free fixtures.
        with patch("compare_corpus.subprocess.run",
                   side_effect=[self.completed(outputs), self.completed(diagnostics)]):
            return list(audit(self.manifest, self.content, self.diagnostic))

    def test_score_boundaries(self):
        for score, expected in ((-1, "<150"), (149.99, "<150"), (150, "150-499"),
                                (499.99, "150-499"), (500, "500-1999"),
                                (1999.99, "500-1999"), (2000, ">=2000")):
            with self.subTest(score=score):
                self.assertEqual(score_bucket(score), expected)

    def test_margin_boundaries(self):
        for scores, expected in (((100,), "single"), ((100, 100), "tie"),
                                 ((100, 91), "<.1"), ((100, 90), "<.5"),
                                 ((100, 51), "<.5"), ((100, 50), ">=.5"),
                                 ((0.1, 0.05), "<.1")):
            with self.subTest(scores=scores):
                self.assertEqual(margin_bucket([{"score": s} for s in scores]), expected)

    def test_reject_empty_and_mixed_manifests_before_probes(self):
        for splits in ((), ("heldout",), ("dev", "heldout")):
            with self.subTest(splits=splits):
                self.make_manifest(splits)
                with patch("confidence_audit.probe") as mocked:
                    with self.assertRaisesRegex(ValueError, "development-only"):
                        list(audit(self.manifest, self.content, self.diagnostic))
                    mocked.assert_not_called()

    def test_reject_mismatched_status_and_unicode_byte_length(self):
        self.make_manifest(gold="fixture é")
        output = self.output("fixture é")
        for diag, message in (
                (self.diagnostic_row(text="fixture é", status="abstainedTie"),
                 "different probe status"),
                (self.diagnostic_row(text="fixture e"), "different probe byte length")):
            with self.subTest(message=message):
                with self.assertRaisesRegex(ValueError, message):
                    self.run_audit([output], [diag])

    def test_reject_malformed_selected_diagnostic(self):
        self.make_manifest()
        invalid = [
            self.diagnostic_row(scores=()),
            self.diagnostic_row(scores=(450, 500)),
            self.diagnostic_row(scores=(float("nan"),)),
            self.diagnostic_row(scores=(float("inf"),)),
            self.diagnostic_row(selected=float("inf")),
        ]
        missing_bytes = self.diagnostic_row()
        del missing_bytes["selectedBytes"]
        invalid.append(missing_bytes)
        for diag in invalid:
            with self.subTest(diag=diag):
                with self.assertRaisesRegex(ValueError, "invalid diagnostic candidate scores"):
                    self.run_audit([self.output()], [diag])

    def test_reject_probe_row_count_mismatch(self):
        self.make_manifest(("dev", "dev"))
        outputs = [self.output(), self.output()]
        diagnostics = [self.diagnostic_row(), self.diagnostic_row()]
        for wrong_outputs, wrong_diags in ((outputs[:1], diagnostics),
                                            (outputs, diagnostics[:1])):
            with self.subTest(outputs=len(wrong_outputs), diagnostics=len(wrong_diags)):
                with self.assertRaisesRegex(ValueError, "probe result count mismatch"):
                    self.run_audit(wrong_outputs, wrong_diags)

    def test_aggregation_reference_exclusion_and_privacy(self):
        self.make_manifest(("dev", "dev", "dev"))
        (self.root / "2.gold").write_text("", encoding="utf-8")
        outputs = [self.output(),
                   self.output("unrelated synthetic secret"),
                   self.output(status="abstainedTie", text="")]
        diagnostics = [self.diagnostic_row(),
                       self.diagnostic_row(text="unrelated synthetic secret", scores=(501,)),
                       self.diagnostic_row(text="", status="abstainedTie", scores=())]
        rows = self.run_audit(outputs, diagnostics)
        by_group = {row["group"]: row for row in rows}
        self.assertEqual(by_group["audit"]["manifest_sha256"],
                         hashlib.sha256(self.manifest.read_bytes()).hexdigest())
        self.assertEqual(by_group["audit"]["total_pages"], 3)
        self.assertEqual(by_group["audit"]["excluded_empty_reference"], 1)
        self.assertIn("not exact text identity", by_group["audit"]["probe_agreement"])
        all_rows = by_group["all"]
        self.assertEqual((all_rows["pages"], all_rows["macro_f1"], all_rows["precision"],
                          all_rows["recall"]), (2, .5, .5, .5))
        self.assertEqual((all_rows["nonempty"], all_rows["nonempty_f1_lt_06"],
                          all_rows["zero_overlap_nonempty"]), (2, 1, 1))
        self.assertEqual(by_group["style:Article"]["pages"], 2)
        self.assertEqual(by_group["lang:en"]["pages"], 2)
        self.assertEqual(by_group["top_margin:single"]["pages"], 1)
        serialized = json.dumps(rows)
        for private in ("fixture expected words", "unrelated synthetic secret", str(self.root)):
            self.assertNotIn(private, serialized)


if __name__ == "__main__":
    unittest.main()
