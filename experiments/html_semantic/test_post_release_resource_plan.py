import unittest
from generalization_resource_modes import post_flags_for_mask, generalized_stage_allowed
from parallel_resource_campaign import validate_modes
from run_post_release_resource_campaign import plan


class PostReleaseResourcePlanTests(unittest.TestCase):
    def test_historical_mask_unchanged_and_new_mask_bounded(self):
        self.assertEqual(len(post_flags_for_mask(511)), 9)
        self.assertEqual(len(post_flags_for_mask(8191)), 13)
        self.assertEqual(len(post_flags_for_mask(131071)), 17)
        for value in (131072, 8192, -1, 2048, 4096, 128, False, "511"):
            with self.assertRaises(ValueError):
                post_flags_for_mask(value)
        for bad in ("ownership-gen-all-8191", "ownership-post-all-8192", "ownership-post-all-0511"):
            self.assertFalse(generalized_stage_allowed(bad))

    def test_plan_is_balanced_and_old_modes_are_exact(self):
        plans = plan("tag", "new", 131071)
        for group in plans.values():
            validate_modes(group["modes"], group["pairs"], 1, len(group["modes"]), 40)
        self.assertEqual(len(plans["main"]["exact"]), 5)
        self.assertEqual(len(plans["explicit"]["exact"]), 5)
        self.assertEqual(len(plans["ownership"]["exact"]), 4)
        self.assertEqual(plans["opt-in"]["exact"], [])
        self.assertIn(("new-full", "new", "ownership-post-all-131071"), plans["opt-in"]["modes"])
        self.assertEqual(len(plans["individual"]["modes"]), 9)


if __name__ == "__main__":
    unittest.main()
