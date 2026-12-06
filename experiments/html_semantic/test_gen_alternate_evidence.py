"""Authored source-only diagnostics, no private corpus access."""
import json
from pathlib import Path
import tempfile
import unittest

from gen_structured_article_history import source_audit
from evaluate_gen_alternates import campaign


class SourceStructuredAuditTest(unittest.TestCase):
    url = "https://publisher.example/article"
    payload = "Independent source field text. " * 10

    def page(self, data, body_script=False, canonical_links=1):
        link = f'<link rel="canonical" href="{self.url}">' * canonical_links
        script = '<script type="application/ld+json">' + (
            data if isinstance(data, str) else json.dumps(data)) + '</script>'
        return ("<html><head>" + link + ("" if body_script else script) +
                "</head><body>" + (script if body_script else "") + "</body></html>").encode()

    def article(self, **claims):
        return {"@context":"https://schema.org", "@type":"Article",
                "articleBody":self.payload, "url":self.url, **claims}

    def test_exact_source_page_declaration(self):
        labels, counts = source_audit(self.page(self.article()))
        self.assertEqual(labels, [{"type":"Article","source_payload":self.payload}])
        self.assertEqual(counts["genericSourcePositive"], 1)
        blog = self.article(**{"@type":"BlogPosting","@id":self.url + "#post",
                              "mainEntityOfPage":{"@type":"WebPage","@id":self.url}})
        self.assertEqual(source_audit(self.page(blog))[0][0]["type"],"BlogPosting")

    def test_source_only_conflicts(self):
        bad = [
            self.article(url="https://other.example/story"),
            self.article(**{"@id":"https://other.example/story#article"}),
            self.article(mainEntityOfPage={"@type":"Product","@id":self.url}),
            self.article(**{"@type":["Article","Product"]}),
            self.article(**{"@context":"https://other.example/schema"}),
        ]
        for node in bad:
            with self.subTest(node_type=node.get("@type")):
                self.assertEqual(source_audit(self.page(node))[0], [])
        self.assertEqual(source_audit(self.page(self.article(),canonical_links=2))[0], [])
        labels, counts = source_audit(self.page(self.article(),body_script=True))
        self.assertEqual(labels, [])
        self.assertEqual(counts["genericOutsideHead"],1)
        self.assertEqual(source_audit(self.page(self.article(**{"@type":"DiscussionForumPosting"})))[1]["foreignTypedBody"],1)

    def test_duplicate_keys_abstain(self):
        source = json.dumps(self.article())[:-1] + ',"@type":"Article"}'
        self.assertEqual(source_audit(self.page(source))[0],[])

    def test_final_diagnostic_guard(self):
        with tempfile.TemporaryDirectory() as temp:
            manifest=Path(temp)/"manifest.json"
            manifest.write_text('[{"partition":"final"}]')
            with self.assertRaises(ValueError):
                campaign(manifest, Path(temp)/"nonexistent-native")
            with self.assertRaises(ValueError):
                campaign(manifest, Path(temp)/"nonexistent-native", allow_consumed=True)


if __name__ == "__main__":
    unittest.main()
