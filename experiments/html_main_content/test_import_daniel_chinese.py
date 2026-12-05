"""Synthetic-only importer regressions; no external corpus/network required."""
import hashlib
import json
from pathlib import Path
import tempfile
import unittest

from analyze_daniel_dev import analyze
from import_daniel_chinese import (
    SOURCE_REVISION, discover_manifests, domain_partition, import_pairs,
    load_exclusions, reference_hash, reference_text,
)


class ImportDanielChineseTests(unittest.TestCase):
    def test_reference_text_and_normalization(self):
        text = reference_text("<p> 第一 段 </p><p>第二段 &amp; <b>内容</b></p>tail")
        self.assertEqual(text, "第一 段\n\n第二段 & 内容\n\ntail")
        self.assertEqual(reference_hash("漢字\n X"), reference_hash("漢字  x"))

    def test_domain_content_dedup_and_private_deterministic_partitions(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            old = root / "existing" / "old"
            old.mkdir(parents=True)
            (old / "old.gold").write_text(" Existing   Reference ", encoding="utf-8")
            old_html = b"<html>existing\nsource</html>"
            (old / "old.html").write_bytes(old_html)
            manifest = old / "manifest.json"
            manifest.write_text(json.dumps([{
                "path": "old.html", "gold": "old.gold",
                "url": "https://old.blocked.example.com/news",
                "sha256": hashlib.sha256(old_html).hexdigest(),
            }]))
            source = root / "source"
            (source / "html").mkdir(parents=True)
            (source / "reference").mkdir()
            languages = {}
            sequence = 0

            def pair(host, body, gold, language="Chinese", missing=False):
                nonlocal sequence
                sequence += 1
                capture = f"20120101_{host}_{sequence:064x}"
                languages[capture] = language
                (source / "html" / capture).write_bytes(body)
                if not missing:
                    (source / "reference" / capture).write_text(gold, encoding="utf-8")

            # Host overlap includes different subdomains and URL-only identity.
            pair("another.example.com", b"<html>unique</html>", "<p>unique</p>")
            # Exact old bytes plus legacy newline-normalized old digest.
            pair("example.net", old_html, "<p>不同</p>")
            pair("example.org", old_html.replace(b"\n", b"\r\n"), "<p>另一篇</p>")
            # Gold normalized exact overlap even on a different domain.
            pair("example.edu", b"<html>different source</html>", "<p>existing reference</p>")
            # Source-internal duplicate reference prevents cross-partition copies.
            pair("one-a.co.uk", b"<html>source one</html>", "<p>重复</p>")
            pair("two-b.co.uk", b"<html>source two</html>", "<p>重复</p>")
            # Same site preserves both distinct articles in a single partition.
            pair("www.multi.net", b"<html>one</html>", "<p>第一</p>")
            pair("news.multi.net", b"<html>two</html>", "<p>第二</p>")
            pair("missing.org", b"<html>missing</html>", "", missing=True)
            pair("english.org", b"<html>English</html>", "<p>English</p>", language="English")
            languages["../../not-a-capture"] = "Chinese"
            (source / "doc_lg.json").write_text(json.dumps(languages))

            exclusions = load_exclusions(discover_manifests(root / "existing"))
            first, second = root / "one", root / "two"
            report = import_pairs(source, first, exclusions)
            self.assertEqual(report["counts"]["existing_domain"], 1)
            self.assertEqual(report["counts"]["existing_content"], 3)
            self.assertEqual(report["counts"]["internal_duplicate"], 1)
            self.assertEqual(report["counts"]["unpaired"], 1)
            self.assertEqual(report["counts"]["invalid_capture_identity"], 1)
            import_pairs(source, second, exclusions)
            rows = []
            for partition in ("dev", "validation", "final"):
                path = first / (partition + ".json")
                self.assertEqual(path.read_bytes(), (second / path.name).read_bytes())
                for row in json.loads(path.read_text()):
                    self.assertEqual(domain_partition(row["registrable_domain"]), partition)
                    self.assertEqual(row["source_revision"], SOURCE_REVISION)
                    self.assertIsNone(row["url"])
                    self.assertEqual(row["sha256"], hashlib.sha256((first / row["path"]).read_bytes()).hexdigest())
                    self.assertEqual((first / row["path"]).stat().st_mode & 0o077, 0)
                    self.assertEqual((first / row["gold"]).stat().st_mode & 0o077, 0)
                    rows.append((partition, row))
            self.assertEqual(len(rows), 3)
            multi = [partition for partition, row in rows if row["registrable_domain"] == "multi.net"]
            self.assertEqual(len(multi), 2)
            self.assertEqual(len(set(multi)), 1)
            self.assertEqual(first.stat().st_mode & 0o077, 0)
            with self.assertRaises(FileExistsError):
                import_pairs(source, first, exclusions)

    def test_exclusion_manifest_is_fail_closed(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "manifest.json"
            path.write_text(json.dumps({"not": "a manifest"}))
            with self.assertRaises(ValueError):
                load_exclusions([path])
            path.write_text(json.dumps([{"path": "x", "gold": "x", "sha256": "not-a-digest"}]))
            with self.assertRaises(ValueError):
                load_exclusions([path])
            with self.assertRaises(ValueError):
                load_exclusions([])

    def test_structural_diagnostics_refuse_heldout_before_invoking_any_probe(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "manifest.json"
            path.write_text(json.dumps([{"split": "heldout", "dataset": "DAnIEL-v2.1"}]))
            with self.assertRaisesRegex(ValueError, "development-only"):
                analyze(path, None, None, None, None)

    def test_original_reserve_excluded_and_path_traversal_refused(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "gold.txt").write_text("existing")
            manifest = root / "manifest.json"
            manifest.write_text(json.dumps([{"path": "x", "gold": "gold.txt",
                "sha256": "a" * 64, "host": "known.example.com"}]))
            reserve = root / "news_articles.json"
            (root / "html").mkdir()
            (root / "html" / "old.html").write_text("original html")
            reserve.write_text(json.dumps([{"link": "https://news.example.org/old",
                "html_file": "old", "text": "Original  Reference"}]))
            domains, html_hashes, gold_hashes, _ = load_exclusions([manifest], reserve)
            self.assertIn("example.org", domains)
            self.assertIn(hashlib.sha256(b"original html").hexdigest(), html_hashes)
            self.assertIn(reference_hash("original reference"), gold_hashes)
            reserve.write_text(json.dumps([{"link": "https://news.example.org/old",
                "html_file": "../escape", "text": "Original"}]))
            with self.assertRaises(ValueError):
                load_exclusions([manifest], reserve)


if __name__ == "__main__":
    unittest.main()
