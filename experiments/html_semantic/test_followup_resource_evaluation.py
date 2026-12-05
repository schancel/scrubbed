import hashlib
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from followup_resource_evaluation import (Mode, benchmark, cohort, cohort_summary,
                                           schedule, size_bucket, run, GC_REQUEST_FIELDS, paired_ratios)


class CohortTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def make_manifest(self, name, rows):
        dest = self.root / name
        dest.mkdir()
        manifest_rows = []
        for i, (body, partition) in enumerate(rows):
            path = dest / f"{i}.html"
            path.write_bytes(body)
            manifest_rows.append({"path": path.name, "partition": partition,
                                  "sha256": hashlib.sha256(body).hexdigest()})
        manifest = dest / "manifest.json"
        manifest.write_text(json.dumps(manifest_rows))
        return manifest

    def test_size_stratified_unique_reproducible_and_mixed(self):
        small, med, large = b"x", b"m" * 65536, b"l" * 1048577
        first = self.make_manifest("base", [(x, "dev") for x in (small, med, small, large)])
        mixed = self.make_manifest("mixed", [(x, "dev") for x in (small, b"comment")])
        selected = cohort(first, [mixed], 1)
        self.assertEqual(selected, cohort(first, [mixed], 1))
        self.assertEqual({p.read_bytes() for p in selected}, {small, med, large, b"comment"})
        summary = cohort_summary(selected, [first, mixed])
        self.assertEqual(summary["size_counts"], {"small": 2, "medium": 1, "oversized": 1})
        self.assertEqual(summary["cohort"], 4)
        self.assertEqual(size_bucket(1048576), "medium")

    def test_rejects_untracked_input_mutation(self):
        base = self.make_manifest("base", [(b"article", "dev")])
        (base.parent / "0.html").write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "hash does not match"):
            cohort(base, [])

    def test_rejects_sealed_or_contaminated_manifest(self):
        base = self.make_manifest("base", [(b"article", "dev")])
        mixed = self.make_manifest("mixed", [(b"comments", "dev"), (b"sealed", "final")])
        with self.assertRaisesRegex(ValueError, "development-only"):
            cohort(base, [mixed])


class BenchmarkTests(unittest.TestCase):
    def setUp(self):
        self.modes = tuple(Mode(name, Path(f"/{name}"), "stage")
                           for name in ("legacy", "article", "discussion", "combined"))

    def test_each_position_balanced_across_repetitions(self):
        for block in (0, 1):
            schedules = [schedule(self.modes, i) for i in range(block*4, (block+1)*4)]
            for position in range(4):
                self.assertEqual({s[position] for s in schedules}, set(self.modes))

    def test_equal_attempts_and_output_identity(self):
        calls = []

        def fake_run(mode, workers, docs, paths):
            calls.append((mode, workers, docs, paths))
            fields = ("attempts", "emitted", "rejected", "quarantined", "output_bytes",
                      "p50_ns", "p95_ns", "wall_ns", "stage_ns", "verification_ns",
                      "gc_bytes", "stage_gc_bytes", "stage_gc_bytes_per_doc",
                      "gc_cycles", "gc_pause_ns", "rss_bytes", "docs_per_second_with_verifier")
            return {**dict.fromkeys(fields, 1), "cohort_output_sha256": mode.name,
                    "workers": workers, "mode": mode.name}

        with patch("followup_resource_evaluation.run", side_effect=fake_run):
            rows = list(benchmark(self.modes, ("p1", "p2", "p3"), 4, 4, (1, 4)))
        self.assertEqual(len(calls), 32)
        self.assertTrue(all(n == 12 and p == ("p1", "p2", "p3") for _, _, n, p in calls))
        self.assertEqual(len([row for row in rows if row.get("summary")]), 8)

    def test_pairs_by_repetition_not_sorted_performance(self):
        fields = ("p50_ns", "p95_ns", "wall_ns", "rss_bytes", "stage_gc_bytes_per_doc",
                  "docs_per_second_with_verifier")
        row = lambda repeat, value: {"repeat": repeat, **dict.fromkeys(fields, value)}
        result = paired_ratios([row(0, 3), row(1, 6)], [row(1, 3), row(0, 1)])
        self.assertEqual(result["p95_ns"], {"median": 2.5, "min": 2.0, "max": 3.0, "pairs": 2})
        with self.assertRaisesRegex(ValueError, "unbalanced"):
            paired_ratios([row(0, 3)], [row(1, 3)])

    def test_detects_replay_mismatch_across_trials(self):
        fake_rows = [{"cohort_output_sha256": "a"}, {"cohort_output_sha256": "b"}]
        with patch("followup_resource_evaluation.run", side_effect=fake_rows):
            with self.assertRaisesRegex(ValueError, "nondeterministic"):
                list(benchmark(self.modes[:1], ("p1",), 1, 2, (1,)))


@unittest.skipUnless(os.getenv("SCRUBD_FOLLOWUP_PROBE"), "native probe not supplied")
class NativeProbeTests(unittest.TestCase):
    def test_actual_executor_balanced_replay_and_raw_limit(self):
        with tempfile.TemporaryDirectory() as directory:
            paths = [Path(directory) / "article.html", Path(directory) / "oversized.html"]
            paths[0].write_text("<html><body><article><h1>City budget released</h1>" +
                                "<p>The council voted to fund a new footpath and repair roads. "
                                "The work will begin after residents are informed.</p>"*3 +
                                "</article></body></html>")
            paths[1].write_bytes(b"x" * 1048577)
            mode = Mode("legacy", Path(os.environ["SCRUBD_FOLLOWUP_PROBE"]),
                        "html-main-content-markdown")
            single = run(mode, 1, 2, paths)
            multi = run(mode, 4, 2, paths)
            self.assertEqual(single["attempts"], 2)
            self.assertEqual(single["emitted"], 1)
            self.assertEqual(single["quarantined"], 1)
            self.assertEqual(multi["attempts"], 8)
            self.assertEqual(multi["cohort_output_sha256"], single["cohort_output_sha256"])
            self.assertEqual(multi["emitted"], 4)
            self.assertEqual(multi["quarantined"], 4)
            self.assertEqual(multi["size_metrics"]["oversized"]["attempts"], 4)
            self.assertGreater(single["stage_gc_bytes"], 0)

    @unittest.skipUnless(os.getenv("SCRUBD_FOLLOWUP_COUNTED_PROBE"),
                         "counted native probe not supplied")
    def test_counting_collector_output_and_byte_parity(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "article.html"
            path.write_text("<html><body><article><h1>City budget released</h1>"
                            "<p>The council voted to repair local roads following a public meeting.</p>"
                            "</article></body></html>")
            ordinary = run(Mode("legacy", Path(os.environ["SCRUBD_FOLLOWUP_PROBE"]),
                                "html-main-content-markdown"), 1, 2, [path])
            counted = run(Mode("legacy", Path(os.environ["SCRUBD_FOLLOWUP_COUNTED_PROBE"]),
                               "html-main-content-markdown", True), 1, 2, [path])
            self.assertEqual(counted["cohort_output_sha256"], ordinary["cohort_output_sha256"])
            self.assertEqual(counted["stage_gc_bytes"], ordinary["stage_gc_bytes"])
            self.assertGreater(counted[GC_REQUEST_FIELDS[0]], 0)
            self.assertGreater(counted["stage_lexbor_alloc_requests"], 0)
            self.assertGreater(counted["stage_lexbor_requested_bytes"], 0)
            self.assertGreaterEqual(counted["stage_gc_extend_requests"], counted["stage_gc_extend_successes"])


if __name__ == "__main__":
    unittest.main()
