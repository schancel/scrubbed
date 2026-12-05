import hashlib
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from audit_explicit_metadata import audit, collect, iso_date


class ExplicitMetadataAuditTests(unittest.TestCase):
    def test_explicit_calendar_validation(self):
        for value in ("2024-02-29", "2024-02-29T23:10:00.25+0100",
                      "2024-02-29 23:10", "2024-02-29T23:10Z"):
            self.assertEqual(iso_date(value), "2024-02-29")
        for value in ("2024-02-30", "2024-02-29T23:60Z",
                      "2024-02-29T23:10+00:60", "2024-02-29T23:10+24:00",
                      "2024-02-29x23:10Z", "2024-02-29T23:10:00 +01:00"):
            self.assertIsNone(iso_date(value))

    def test_head_and_typed_graph_corroboration(self):
        ev = collect(b'''<html><head><title>Report | Publisher</title>
        <meta property="og:title" content="Report">
        <meta name="author" content="Alex Writer; Sam Writer">
        <meta property="article:published_time" content="2024-02-29T23:10Z">
        <meta property="article:modified_time" content="2024-03-01">
        <script type="application/ld+json">{"@graph":[
          {"@type":"Person","@id":"#person","name":"Alex Writer"},
          {"@type":"AnalysisNewsArticle","headline":"Report","datePublished":"2024-02-29",
           "author":[{"@id":"#person"},{"@type":"Person","name":"Sam Writer"}]},
          {"@type":"Comment","headline":"Wrong","author":"Commenter","datePublished":"2024-03-02"}
        ]}</script></head><body><meta name="author" content="Unscoped"></body></html>''')
        self.assertEqual(ev["title"]["browser-title"], {"report | publisher"})
        self.assertEqual(ev["title"]["og:title"], {"report"})
        self.assertEqual(ev["title"]["typed-ldjson"], {"report"})
        self.assertEqual(ev["author"]["typed-ldjson"], {"alex writer; sam writer"})
        self.assertEqual(ev["author"]["author"], {"alex writer; sam writer"})
        self.assertEqual(ev["publish_date"]["typed-ldjson"], {"2024-02-29"})
        self.assertEqual(ev["publish_date"]["article:published_time"], {"2024-02-29"})
        self.assertEqual(len(ev["publish_date"]), 2)

    def test_conflicting_graph_references_abstain_and_no_url_author(self):
        ev = collect(b'''<html><head><meta property="article:author" content="https://example.test/author">
        <script type="application/ld+json">{"@graph":[
          {"@type":"Person","@id":"#a","name":"Person A"},
          {"@type":"Person","@id":"#a","name":"Person B"},
          {"@type":"Article","author":[{"@id":"#a"},"Known Writer"]}
        ]}</script></head></html>''')
        self.assertFalse(ev["author"])

    def test_dev_only_guard(self):
        with TemporaryDirectory() as tmp:
            m = Path(tmp) / "manifest.json"
            for rows in ([], [{"split":"heldout"}], [{"split":"dev"}, {"split":"heldout"}]):
                m.write_text(json.dumps(rows))
                with patch("audit_explicit_metadata.probe") as probe:
                    with self.assertRaisesRegex(ValueError, "development-only"):
                        list(audit(m, []))
                    probe.assert_not_called()

    def test_aggregate_matching_conflict_and_no_raw_output(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            p = root / "fixture.html"
            p.write_text('<html><head><title>Private fixture | Publisher</title>'
                         '<meta property="og:title" content="Private fixture">'
                         '<meta name="twitter:title" content="Private fixture">'
                         '<meta name="author" content="Private Author"></head></html>')
            m = root / "manifest.json"
            m.write_text(json.dumps([{"split": "dev", "path": p.name,
                "language": "en", "metadata": {"title":"Private fixture",
                                               "author":"Private Author"}}]))
            initial = [{"title":"Private fixture | Publisher","author":""}]
            current = [{"title":"Private fixture","author":"Private Author"}]
            with patch("audit_explicit_metadata.probe", side_effect=[(initial, 0), (current, 0)]):
                rows = list(audit(m, [root/"old", root/"new"]))
            by_group = {row["group"]:row for row in rows}
            self.assertEqual(by_group["audit"]["manifest_sha256"],
                             hashlib.sha256(m.read_bytes()).hexdigest())
            t = by_group["title"]
            self.assertEqual(t["matching_conflict"], 1)
            self.assertEqual(t["matching_multi_channel"], 1)
            self.assertEqual(t["initial_matching_evidence_exact"], 0)
            self.assertEqual(t["current_matching_evidence_exact"], 1)
            self.assertEqual(by_group["author"]["current_matching_unconflicted_exact"], 1)
            self.assertEqual(by_group["publish_date"]["noncomparable"], 1)
            self.assertNotIn("Private", json.dumps(rows))
            self.assertNotIn(tmp, json.dumps(rows))


if __name__ == "__main__":
    unittest.main()
