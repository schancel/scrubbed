import unittest
from followup_stack_profile import summarize


class ProfileTests(unittest.TestCase):
    def test_exclusive_phase_attribution(self):
        report = """Call graph:
    100 Thread_main
    + 100 join
    120 Thread_worker
      120 workerThread
      + 110 runCompiledJob
        + 60 _D7effects9html_tree parseImpl
        + ! 15 _D7effects9html_tree observe
        + ! : 5 malloc
        + 20 extractMainContent
        + 15 extractSemanticBlocks
        + 10 renderMarkdown
      + 10 verifier

Total number in stack (recursive counted multiple, when >=5):
"""
        result = summarize(report)
        self.assertEqual(result["stage_stack_observations"], 110)
        self.assertEqual(result["phase_observations"], {
            "parse_tree": 60, "legacy_article_select": 20,
            "markdown_render": 10, "discussion_select": 15, "executor_other": 5})
        self.assertEqual(result["allocator_stack_observations"], {"parse_tree": 5})

    def test_source_metadata_stage_owning_frame_attribution(self):
        report = """Call graph:
    9 Thread_worker
      9 workerThread
        9 runCompiledJob
          5 effects.html_metadata_annotate_stage.apply
            4 _D7effects9html_tree parseImpl
          4 extractSemanticBlocks
            3 _D7effects9html_tree parseImpl
Total number in stack
"""
        result = summarize(report)
        self.assertEqual(result["phase_observations"]["parse_tree"], 7)
        self.assertEqual(result["source_metadata_stage_observations"]["parse_tree"], 4)

    def test_architecture_owner_categories_preserve_deeper_native_parser(self):
        report = """Call graph:
    10 Thread_worker
      10 workerThread
        10 runCompiledJob
          5 effects.html_document_analysis.build
            4 _D7effects9html_tree parseImpl
          2 effects.html_owned_regions.select
          1 effects.html_alternate_representations.reconcile
          1 effects.html_discussion_graph.build
          1 effects.html_ownership_projection.project
Total number in stack
"""
        result = summarize(report)
        self.assertEqual(result["phase_observations"], {"parse_tree": 4,
            "shared_document_analysis": 1, "owned_editorial_regions": 2,
            "alternate_representation": 1, "discussion_graph": 1,
            "region_projection": 1})

    def test_generalization_leaf_attribution(self):
        report = """Call graph:
    6 Thread_worker
      6 workerThread
        6 runCompiledJob
          4 effects.html_editorial_clusters.select
            3 effects.html_tree.parseHtml
          2 effects.html_document_support.associate
Total number in stack
"""
        self.assertEqual(summarize(report)["phase_observations"], {
            "parse_tree": 3, "fragmented_editorial_clusters": 1, "document_support": 2})

    def test_ignores_nested_recursion_as_allocation_invocations(self):
        report = """Call graph:
    3 Thread_worker
      3 workerThread
        3 runCompiledJob
          3 _D7effects9html_tree
            3 gc_malloc
              3 malloc
Total number in stack
"""
        self.assertEqual(summarize(report)["allocator_stack_observations"], {"parse_tree": 3})

    def test_copy_samples_are_overlapping_not_counted_as_calls(self):
        report = """Call graph:
    3 Thread_worker
      3 workerThread
        3 runCompiledJob
          3 extractSemanticBlocks
            3 Content4copy
              3 memcpy
Total number in stack
"""
        result = summarize(report)
        self.assertEqual(result["copy_stack_observations"], {"discussion_select": 3})
        self.assertEqual(result["phase_observations"], {"discussion_select": 3})


if __name__ == "__main__":
    unittest.main()
