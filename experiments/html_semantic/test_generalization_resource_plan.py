import unittest

from generalization_resource_modes import flags_for_mask
from parallel_resource_campaign import validate_modes
from run_generalization_resource_campaign import campaign_plan


class GeneralizationResourcePlanTests(unittest.TestCase):
    def test_zero_mask_keeps_only_core(self):
        plans = campaign_plan("prior", "reference", "candidate", 0)
        self.assertEqual(list(plans), ["core"])
        self.assertIn(("candidate-generalized", "candidate", "ownership-gen-all-0"),
                      plans["core"]["modes"])

    def test_maximal_mask_every_plan_is_valid_balanced_and_paired(self):
        mask = 511
        flags_for_mask(mask)
        plans = campaign_plan("prior", "reference", "candidate", mask)
        self.assertEqual(set(plans), {"core", "editorial-structure", "evidence-identity"})
        stages = set()
        for plan in plans.values():
            validate_modes(plan["modes"], plan["pairs"], 1, len(plan["modes"]), 40)
            stages.update(mode[2] for mode in plan["modes"])
        self.assertTrue({"ownership-gen-all-511", "ownership-gen-source-511",
                         "ownership-generalized-editorial", "ownership-generalized-unclassified",
                         "ownership-generalized-tables", "ownership-generalized-document-support",
                         "ownership-generalized-primary-column-support", "ownership-generalized-alternates",
                         "ownership-generalized-discussion", "ownership-generalized-metadata",
                         "ownership-generalized-metadata-source", "ownership-generalized-structured-alternates"} <= stages)

    def test_rejected_flags_are_not_enabled(self):
        plans = campaign_plan("prior", "reference", "candidate", 16)
        self.assertNotIn("editorial-structure", plans)
        self.assertFalse(any("alternates" in mode[2] or "discussion" in mode[2] for mode in
                             plans["evidence-identity"]["modes"]))
        structured = campaign_plan("prior", "reference", "candidate", 256)
        self.assertEqual(structured["evidence-identity"]["pairs"], [("structured-alternates", "base-alternates")])
        self.assertEqual(len(structured["evidence-identity"]["modes"]), 2)
        with self.assertRaises(ValueError):
            campaign_plan("prior", "reference", "candidate", 128)


if __name__ == "__main__":
    unittest.main()
