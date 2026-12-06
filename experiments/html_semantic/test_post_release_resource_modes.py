"""Actual v1.2.0 one-to-one shared-parser resource aliases, not simulated stages."""
import os
from pathlib import Path
import tempfile
import unittest

from followup_resource_evaluation import Mode, run


@unittest.skipUnless(os.getenv("SCRUBD_FOLLOWUP_PROBE") and os.getenv("SCRUBD_FOLLOWUP_COUNTED_PROBE"),
                     "release-native ordinary/counted probes not supplied")
class ReleasedSharedResourceTests(unittest.TestCase):
    def setUp(self):
        self.ordinary = Path(os.environ["SCRUBD_FOLLOWUP_PROBE"])
        self.counted = Path(os.environ["SCRUBD_FOLLOWUP_COUNTED_PROBE"])

    def compare(self, old_stage, fused_stage, paths):
        attempts = len(paths)
        old = run(Mode("old", self.ordinary, old_stage), 1, attempts, paths)
        fused = run(Mode("fused", self.ordinary, fused_stage), 1, attempts, paths)
        for key in ("cohort_content_sha256", "cohort_metadata_values_sha256",
                    "emitted", "quarantined", "rejected", "output_bytes"):
            self.assertEqual(old[key], fused[key], key)
        for previous, stage in ((old, old_stage), (fused, fused_stage)):
            counted = run(Mode("counted", self.counted, stage, True), 1, attempts, paths)
            self.assertEqual(previous["cohort_output_sha256"], counted["cohort_output_sha256"])
            if stage == old_stage:
                old_counted = counted
            else:
                fused_counted = counted
        return old, fused, old_counted, fused_counted

    def test_plain_markdown_and_explicit_renderer_profiles(self):
        with tempfile.TemporaryDirectory() as directory:
            directory = Path(directory)
            valid, abstaining, oversized = (directory / f"{x}.html" for x in ("valid", "abstaining", "oversized"))
            headline = "<head><title>Authored municipal report</title><meta name='author' content='Staff reporter'></head>"
            body = "The community consultation considered maintenance plans and published a written municipal report. " * 12
            valid.write_text("<html>" + headline + "<body><article><p>" + body +
                             " Persian joining example می‌روم.</p></article></body></html>")
            abstaining.write_text("<html>" + headline + "<body><nav>Menu</nav></body></html>")
            oversized.write_bytes(b"x" * (1024 * 1024 + 1))
            for old_stage, fused_stage in (("metadata-plain", "native-shared-plain"),
                                           ("metadata-article", "native-shared-article"),
                                           ("metadata-article-all", "native-shared-article-all")):
                old, fused, counted_old, counted_fused = self.compare(old_stage, fused_stage,
                                                                     [valid, abstaining, oversized])
                self.assertEqual(old["emitted"], 1)
                self.assertEqual(fused["quarantined"], 2)
                self.assertNotEqual(old["cohort_failed_payload_sha256"], fused["cohort_failed_payload_sha256"])
                self.assertEqual(counted_old["stage_native_parse_calls"], 4)
                self.assertEqual(counted_fused["stage_native_parse_calls"], 2)

    def test_automatic_charset_is_bom_aware_not_a_legacy_encoding_guess(self):
        with tempfile.TemporaryDirectory() as directory:
            directory = Path(directory)
            valid, malformed = directory / "utf16-bom.html", directory / "bad.html"
            body = "The inspection team published a detailed report. 城市水務報告. " * 12
            valid.write_bytes(("<article><h1>城市水務報告</h1><p>" + body + "</p></article>").encode("utf-16"))
            malformed.write_bytes(b"<article>bad\xff</article>")
            old, fused, counted_old, counted_fused = self.compare("metadata-article-auto",
                                                                 "native-shared-article-auto",
                                                                 [valid, malformed])
            self.assertEqual(old["emitted"], 1)
            self.assertEqual(fused["quarantined"], 1)
            self.assertEqual(counted_old["stage_native_parse_calls"], 2)
            self.assertEqual(counted_fused["stage_native_parse_calls"], 1)
            # Explicit UTF-8 is a different authority; it must not override a
            # conflicting UTF-16 BOM or accept the malformed byte sequence.
            forced = run(Mode("forced", self.counted, "native-shared-article", True), 1, 2, [valid, malformed])
            self.assertEqual(forced["quarantined"], 2)
            self.assertEqual(forced["stage_native_parse_calls"], 0)


if __name__ == "__main__":
    unittest.main()
