#!/usr/bin/env python3
import os
from pathlib import Path
import tempfile
import unittest

from followup_resource_evaluation import Mode, run
from parallel_resource_campaign import comparisons, validate_modes, parse_summaries
from verify_parallel_resource_campaign import verify, IDENTITY


class CampaignTests(unittest.TestCase):
    def test_mode_labels_and_complete_balanced_rotations(self):
        modes = [("legacy", "abc", "metadata-article"),
                 ("previous", "def", "metadata-article"),
                 ("combined", "ghi", "metadata-discussion")]
        validate_modes(modes, [("previous", "legacy"), ("combined", "previous")], 4, 6, 20)
        for repeats in (2, 5, 13):
            with self.assertRaisesRegex(ValueError, "balanced mode rotations"):
                validate_modes(modes, [("combined", "legacy")], 4, repeats, 20)
        with self.assertRaisesRegex(ValueError, "need 2–10 distinct"):
            validate_modes(modes + modes[:1], [("combined", "legacy")], 4, 4, 20)
        with self.assertRaisesRegex(ValueError, "existing mode labels"):
            validate_modes(modes, [("combined", "never-seen")], 4, 3, 20)

    def test_parse_summaries_require_reproducible_counts(self):
        rows = [{"mode": "prior", "workers": 1, "attempts": 4, "stage_native_parse_calls": 8},
                {"mode": "prior", "workers": 1, "attempts": 4, "stage_native_parse_calls": 8}]
        self.assertEqual(list(parse_summaries(rows))[0]["calls_per_attempt"], 2)
        rows[1]["stage_native_parse_calls"] = 7
        with self.assertRaisesRegex(ValueError, "nonreproducible"):
            list(parse_summaries(rows))

    def test_ordinary_count_instrumented_event_parity(self):
        identity = {key: "same" for key in IDENTITY}
        identity["revisions"] = {"prior": "abc"}
        identity["cohort"] = 1
        ordinary = [{**identity, "gc_request_instrumented": False, "cycles": 2, "repetitions": 2}]
        counted = [{**identity, "gc_request_instrumented": True, "cycles": 1, "repetitions": 2}]
        for workers in (1, 4):
            row = {"mode": "prior", "workers": workers, "summary": True,
                   "cohort_output_sha256": "same", "attempts": workers * 2,
                   "emitted": workers * 2, "quarantined": 0, "rejected": 0,
                   "output_bytes": workers * 20}
            ordinary.append(row)
            count_row = {**row, "attempts": workers, "emitted": workers,
                         "output_bytes": workers * 10}
            counted.append(count_row)
            for repeat in (0, 1):
                ordinary.append({**row, "summary": False, "repeat": repeat,
                                 "deterministic_attempts": workers * 2})
                counted.append({**count_row, "summary": False, "repeat": repeat,
                                "deterministic_attempts": workers, "stage_native_parse_calls": workers})
            counted.append({"mode": "prior", "workers": workers,
                            "native_parse_summary": True, "native_parse_calls": workers, "calls_per_attempt": 1.0})
        self.assertTrue(verify(ordinary, counted)["parity_verified"])
        counted[1]["cohort_output_sha256"] = "other"
        with self.assertRaisesRegex(ValueError, "actual rows"):
            verify(ordinary, counted)

    def test_explicit_matched_reference_is_not_legacy(self):
        fields = ("p50_ns", "p95_ns", "wall_ns", "rss_bytes", "stage_gc_bytes_per_doc",
                  "docs_per_second_with_verifier")
        rows = [{"mode": label, "workers": workers, "repeat": repeat,
                 **dict.fromkeys(fields, value * repeat)}
                for label, value in (("legacy", 1), ("prior", 5), ("candidate", 10))
                for workers in (1, 4) for repeat in (1, 2)]
        measured = list(comparisons(rows, [("candidate", "prior")]))
        self.assertEqual([(r["workers"], r["reference"], r["paired_ratios"]["p95_ns"]["median"])
                          for r in measured], [(1, "prior", 2.0), (4, "prior", 2.0)])

    def test_ownership_modes_and_cross_stage_value_parity_are_explicit(self):
        modes = [("old", "abc", "metadata-discussion"), ("fused", "def", "ownership-fused")]
        validate_modes(modes, [("fused", "old")], 2, 2, 13)
        fields = ("p50_ns", "p95_ns", "wall_ns", "rss_bytes", "stage_gc_bytes_per_doc",
                  "docs_per_second_with_verifier")
        rows = [{ "mode": mode, "workers": workers, "repeat": repeat,
                  **dict.fromkeys(fields, 1), "cohort_content_sha256": "same",
                  "cohort_metadata_values_sha256": "old" if mode == "old" else "new"}
                for mode in ("old", "fused") for workers in (1, 4) for repeat in (0, 1)]
        measured = list(comparisons(rows, [("fused", "old")]))
        self.assertTrue(all(row["cohort_content_sha256_equal"] for row in measured))
        self.assertTrue(all(not row["cohort_metadata_values_sha256_equal"] for row in measured))



@unittest.skipUnless(os.getenv("SCRUBD_FOLLOWUP_PROBE"), "native probe not supplied")
class PipelineResourceTests(unittest.TestCase):
    def test_actual_metadata_and_extraction_pipelines(self):
        with tempfile.TemporaryDirectory() as directory:
            raw = Path(directory) / "source.html"
            raw.write_text('<html><head><meta property="og:title" content="River repairs">'
                           '<meta name="author" content="Synthetic Reporter"></head><body><article>'
                           '<h1>City budget released</h1><p>The council voted to fund a new footpath '
                           'and repair roads. The work will begin after residents are informed.</p>'
                           '<p>Public funding was approved in Tuesday evening meeting. The municipal council '
                           'also set aside money for parks and community-center renovations.</p>'
                           '<p>Residents can ask questions at the next scheduled public meeting. City staff plan '
                           'to publish regular project updates over the next three months.</p>'
                           '</article><section class="comments"><h2>Comments</h2>'
                           '<div class="comment" id="comment-1"><p>Our road is also in need of repairs.</p>'
                           '</div></section></body></html>')
            binary = Path(os.environ["SCRUBD_FOLLOWUP_PROBE"])
            modes = [Mode(label, binary, key) for label, key in (
                ("raw-article", "html-main-content-markdown"),
                ("metadata-only", "html-metadata-annotate"),
                ("annotated-article", "metadata-article"),
                ("annotated-discussion", "metadata-discussion"))]
            for mode in modes:
                single = run(mode, 1, 2, [raw])
                multi = run(mode, 4, 2, [raw])
                self.assertEqual(single["cohort_output_sha256"], multi["cohort_output_sha256"])
                self.assertGreaterEqual(single["emitted"], 2, mode.name)
                if mode.name == "metadata-only":
                    self.assertEqual(single["output_bytes"], raw.stat().st_size * 2)
            single_annotation = run(modes[2], 1, 2, [raw])
            single_extract = run(modes[0], 1, 2, [raw])
            # Same visible extraction bytes; complete digest includes source
            # metadata that was previously outside the timed benchmark.
            self.assertEqual(single_annotation["output_bytes"], single_extract["output_bytes"])
            self.assertNotEqual(single_annotation["cohort_output_sha256"],
                                single_extract["cohort_output_sha256"])


    @unittest.skipUnless(os.getenv("SCRUBD_PARALLEL_SOURCE_PROBE"), "source-option runtime not supplied")
    def test_source_metadata_aliases_preserve_extraction_bytes(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "source.html"
            path.write_text('<html lang="en-US"><head><meta name="publisher" content="Synthetic Gazette">'
                            '<link rel="canonical" href="/articles/sample"></head><body><article>'
                            '<p>The local council approved a new street repair schedule after a public meeting. '
                            'Officials will publish updated construction dates after consultation with residents.</p>'
                            '<p>Public libraries will remain available and staff are preparing new programs.</p>'
                            '</article></body></html>')
            runtime = Path(os.environ["SCRUBD_PARALLEL_SOURCE_PROBE"])
            for stage in ("article", "discussion"):
                default = run(Mode("default", runtime, f"metadata-{stage}"), 1, 2, [path])
                explicit = run(Mode("source", runtime, f"metadata-{stage}-source"), 1, 2, [path])
                multi = run(Mode("source", runtime, f"metadata-{stage}-source"), 4, 2, [path])
                self.assertEqual(default["output_bytes"], explicit["output_bytes"], stage)
                self.assertNotEqual(default["cohort_output_sha256"], explicit["cohort_output_sha256"], stage)
                self.assertEqual(explicit["cohort_output_sha256"], multi["cohort_output_sha256"], stage)

    def test_gfm_aliases_follow_actual_option_authority(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "table.html"
            path.write_text("<article><h1>Library opening hours</h1>"
                            "<p>The library reopened Monday after renovations. The council published a schedule. "
                            "Residents can use the following services at the indicated hours.</p>"
                            "<table><tr><td>Branch</td><td>Opening</td></tr>"
                            "<tr><td rowspan='2'>East</td><td>Monday 9 AM</td></tr>"
                            "<tr><td>Tuesday 8 AM</td></tr></table>"
                            "<p>The building will offer new reading spaces and public meetings throughout the year. "
                            "The Persian sign uses می\u200cروم in the sample announcement.</p>"
                            "</article>")
            baseline = Path(os.environ["SCRUBD_FOLLOWUP_PROBE"])
            default = run(Mode("default", baseline, "html-markdown"), 1, 2, [path])
            gfm = run(Mode("old-gfm", baseline, "html-markdown-gfm"), 1, 2, [path])
            self.assertNotEqual(default["cohort_output_sha256"], gfm["cohort_output_sha256"])
            if candidate := os.getenv("SCRUBD_PARALLEL_STRUCTURE_PROBE"):
                runtime = Path(candidate)
                old = run(Mode("candidate-old-gfm", runtime, "html-markdown-gfm"), 1, 2, [path])
                spans = run(Mode("candidate-spans", runtime, "html-markdown-spans"), 1, 2, [path])
                self.assertNotEqual(old["cohort_output_sha256"], spans["cohort_output_sha256"])
                if os.getenv("SCRUBD_PARALLEL_JOIN_PROBE"):
                    opts = run(Mode("candidate-all", runtime, "html-markdown-all"), 1, 2, [path])
                    self.assertNotEqual(opts["cohort_output_sha256"], spans["cohort_output_sha256"])
                # Both metadata+article aliases must resolve through the real
                # article registration, not silently fall back to defaults.
                for stage in ("metadata-article-gfm", "metadata-article-spans"):
                    annotated = run(Mode(stage, runtime, stage), 1, 2, [path])
                    self.assertGreaterEqual(annotated["emitted"], 2)

    @unittest.skipUnless(os.getenv("SCRUBD_PARALLEL_PARSE_PROBE"), "counted native parse probe not supplied")
    def test_real_native_boundary_parse_counts(self):
        with tempfile.TemporaryDirectory() as directory:
            article = Path(directory) / "article.html"
            oversized = Path(directory) / "oversized.html"
            article.write_text("<article><p>Local officials approved road repairs after public consultation. " * 4 +
                               "</p></article>")
            oversized.write_bytes(b"x" * 1048577)
            ordinary = Path(os.environ["SCRUBD_FOLLOWUP_PROBE"])
            counted = Path(os.environ["SCRUBD_PARALLEL_PARSE_PROBE"])
            for stage, expected in (("html-metadata-annotate", 1),
                                    ("html-main-content-markdown", 1),
                                    ("html-discussion-split", 1),
                                    ("metadata-article", 2),
                                    ("metadata-discussion", 2)):
                normal = run(Mode("normal", ordinary, stage), 1, 2, [article, oversized])
                counter = run(Mode("counted", counted, stage, True), 1, 2, [article, oversized])
                self.assertEqual(counter["cohort_output_sha256"], normal["cohort_output_sha256"], stage)
                self.assertEqual(counter["stage_native_parse_calls"], expected, stage)
                self.assertEqual(counter["size_metrics"]["oversized"]["attempts"], 1, stage)
                self.assertEqual(counter["quarantined"], 1, stage)


    @unittest.skipUnless(os.getenv("SCRUBD_ARCH_OWNERSHIP_PROBE") and os.getenv("SCRUBD_ARCH_COUNTED_PROBE"),
                        "actual ownership and counted probes not supplied")
    def test_actual_fused_pipeline_single_parse_preserves_payload_values_and_content(self):
        with tempfile.TemporaryDirectory() as directory:
            article = Path(directory) / "article.html"
            oversized = Path(directory) / "oversized.html"
            article.write_text('<html lang="en-US"><head><meta name="publisher" content="Synthetic Gazette">'
                '<meta name="author" content="Synthetic Reporter"><link rel="canonical" href="/article">'
                '</head><body><article><h1>Council report</h1><div itemprop="articleBody">'
                '<p>The local council approved a new street repair schedule after a public meeting. Residents '
                'can attend a second meeting and review the documents independently.</p><p>The council '
                'will review comments and prepare a final report. The library will remain open during repairs.</p>'
                '</div><section class="comments"><div itemscope itemtype="https://schema.org/Comment">'
                '<span itemprop="author">Reader One</span><p itemprop="text">Our road has the same problem '
                'and we need a safe crossing for students.</p></div></section></article></body></html>')
            oversized.write_bytes(b"x" * 1048577)
            ordinary = Path(os.environ["SCRUBD_ARCH_OWNERSHIP_PROBE"])
            counted = Path(os.environ["SCRUBD_ARCH_COUNTED_PROBE"])
            for legacy, fused, expected in (("html-discussion-split", "ownership-default", 1),
                ("metadata-discussion", "ownership-fused", 2),
                ("metadata-discussion-source", "ownership-fused-source", 2)):
                old = run(Mode("old", ordinary, legacy), 1, 2, [article, oversized])
                new = run(Mode("fused", ordinary, fused), 1, 2, [article, oversized])
                self.assertGreaterEqual(old["emitted"], 1)
                self.assertEqual(old["cohort_content_sha256"], new["cohort_content_sha256"], fused)
                self.assertEqual(old["cohort_metadata_values_sha256"], new["cohort_metadata_values_sha256"], fused)
                self.assertEqual(old["output_bytes"], new["output_bytes"], fused)
                old_count = run(Mode("old", counted, legacy, True), 1, 2, [article, oversized])
                new_count = run(Mode("fused", counted, fused, True), 1, 2, [article, oversized])
                self.assertEqual(old_count["cohort_output_sha256"], old["cohort_output_sha256"], legacy)
                self.assertEqual(new_count["cohort_output_sha256"], new["cohort_output_sha256"], fused)
                self.assertEqual(old_count["stage_native_parse_calls"], expected)
                self.assertEqual(new_count["stage_native_parse_calls"], 1)
                self.assertEqual(new_count["quarantined"], 1)

            # The sequential pipeline can retain an earlier committed title
            # annotation on extraction abstention; the fused stage must not
            # publish it. Replays include each failed payload digest exactly.
            abstaining = Path(directory) / "abstaining.html"
            abstaining.write_text("<head><title>Authored metadata</title></head><body></body>")
            old = run(Mode("old-abstain", ordinary, "metadata-discussion"), 1, 2, [abstaining])
            fused = run(Mode("fused-abstain", ordinary, "ownership-fused"), 1, 2, [abstaining])
            self.assertEqual(old["quarantined"], fused["quarantined"])
            self.assertEqual(fused["quarantined"], 2)
            self.assertEqual(old["cohort_content_sha256"], fused["cohort_content_sha256"])
            self.assertNotEqual(old["cohort_failed_payload_sha256"], fused["cohort_failed_payload_sha256"])
            fused_count = run(Mode("fused-abstain", counted, "ownership-fused", True), 1, 2, [abstaining])
            self.assertEqual(fused_count["cohort_failed_payload_sha256"], fused["cohort_failed_payload_sha256"])

if __name__ == "__main__":
    unittest.main()
