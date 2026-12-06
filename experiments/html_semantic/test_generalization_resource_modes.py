"""Bounds and explicit prerequisites for actual generalization stage aliases."""
import unittest
import os
from pathlib import Path
import tempfile
from generalization_resource_modes import (
    GENERALIZED_FLAGS, GENERALIZATION_ALIASES, flags_for_mask, generalized_stage_allowed,
)


class GeneralizationModeTests(unittest.TestCase):
    def test_mask_only_accepts_finitely_named_meaningful_options(self):
        self.assertEqual(flags_for_mask(0), ())
        self.assertEqual(flags_for_mask(511), GENERALIZED_FLAGS)
        self.assertEqual(flags_for_mask(5), (GENERALIZED_FLAGS[0], GENERALIZED_FLAGS[2]))
        self.assertEqual(flags_for_mask(192), GENERALIZED_FLAGS[6:8])
        for invalid in (-1, 512, 128, True, "5", None):
            with self.assertRaises(ValueError):
                flags_for_mask(invalid)
        for stage in [*GENERALIZATION_ALIASES, "ownership-gen-all-0", "ownership-gen-source-511", "ownership-gen-all-192"]:
            self.assertTrue(generalized_stage_allowed(stage), stage)
        for stage in ["ownership-all", "ownership-gen-all-512", "ownership-gen-all-128", "ownership-gen-all-01",
                      "ownership-gen-source-999", "ownership-gen-all-", "ownership-gen-unknown-0"]:
            self.assertFalse(generalized_stage_allowed(stage), stage)


@unittest.skipUnless(os.getenv("SCRUBD_ARCH_OWNERSHIP_PROBE"), "native mode alias probe not supplied")
class NativeMaskParityTests(unittest.TestCase):
    def test_zero_mask_is_exact_prior_profile(self):
        from followup_resource_evaluation import Mode, run
        from generalization_selector_profile import EVENT_DIGESTS
        binary = Path(os.environ["SCRUBD_ARCH_OWNERSHIP_PROBE"])
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "authored.html"
            path.write_text("<html lang='en'><head><title>Authored public report</title>"
                            "<meta name='publisher' content='Synthetic Gazette'>"
                            "<link rel='canonical' href='/sample'></head><body><article>"
                            "<p>" + "City staff released a report about the municipal budget and local community. " * 12 +
                            "</p><section><p>Additional source evidence.</p></section></article></body></html>")
            for previous, masked in (("ownership-all", "ownership-gen-all-0"),
                                     ("ownership-all-source", "ownership-gen-source-0")):
                ref = run(Mode("ref", binary, previous), 1, 1, [path])
                candidate = run(Mode("cand", binary, masked), 1, 1, [path])
                self.assertGreaterEqual(ref["emitted"], 1)
                self.assertEqual({key: ref[key] for key in EVENT_DIGESTS},
                                 {key: candidate[key] for key in EVENT_DIGESTS})


if __name__ == "__main__":
    unittest.main()
