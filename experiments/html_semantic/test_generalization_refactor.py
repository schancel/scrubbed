"""Refactor equality differs from independent quality-candidate comparisons."""
import unittest
from unittest.mock import patch

from verify_generalization_refactor import verify_pairs
from generalization_selector_profile import EVENT_DIGESTS


class RefactorParityTests(unittest.TestCase):
    def rows(self):
        return {(label, workers): {**dict.fromkeys(EVENT_DIGESTS, "digest"),
                "attempts": workers, "emitted": workers, "rejected": 0,
                "quarantined": 0, "output_bytes": workers}
                for label in ("ref", "cand") for workers in (1, 4)}

    def test_same_stage_and_complete_event_identity_required(self):
        rows = self.rows()
        report = [{"implementations": {"ref": "stage", "cand": "stage"}}]
        with patch("verify_generalization_refactor.verify", return_value={"parity_verified": True}), \
                patch("verify_generalization_refactor.verified_summaries", return_value=rows):
            result = verify_pairs(report, [], [("cand", "ref")])
            self.assertEqual(len(result["pure_refactor_pairs"]), 2)
            # Other fingerprints match; whole event (identity/output names)
            # disagreement must still prevent refactor acceptance.
            rows["cand", 4]["cohort_output_sha256"] = "changed"
            with self.assertRaisesRegex(ValueError, "complete stage event identity"):
                verify_pairs(report, [], [("cand", "ref")])
            with self.assertRaisesRegex(ValueError, "same-stage"):
                verify_pairs([{"implementations": {"ref": "stage", "cand": "other"}}], [],
                             [("cand", "ref")])


if __name__ == "__main__":
    unittest.main()
