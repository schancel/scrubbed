"""Unit tests for the Python ctypes bindings to libscrubbed."""

from __future__ import annotations

import concurrent.futures
import unittest

import scrubbed
from scrubbed import (
    SCRUBBED_ERR_INVALID_ARG,
    SCRUBBED_ERR_INVALID_UTF8,
    SCRUBBED_ERR_LIMIT,
    InvalidArgError,
    InvalidUtf8Error,
    LimitError,
    PiiResult,
    ScrubbedError,
    detect_language,
    extract_main_content,
    fix_mojibake,
    scan_pii,
    structured_extract,
)

ARTICLE_HTML = (
    "<html><body>"
    "<nav><a href='/'>Home</a><a href='/about'>About</a></nav>"
    "<article>"
    "<h1>Deterministic Extraction</h1>"
    "<p>This is a substantial main article paragraph with plenty of real content "
    "so that the deterministic main-content scoring algorithm selects it cleanly "
    "without abstaining on length thresholds.</p>"
    "<p>Here is a second substantive paragraph with additional sentences discussing "
    "deterministic HTML extraction and clean Markdown rendering.</p>"
    "</article>"
    "</body></html>"
)

NAV_ONLY_HTML = "<html><body><nav><a href='/'>Hi</a></nav></body></html>"

JOB_HTML = (
    "<html><head><script type='application/ld+json'>"
    '{"@context":"https://schema.org","@type":"JobPosting","title":"Systems Engineer"}'
    "</script></head><body><span class='lot'>Lot #42</span></body></html>"
)

EN_TEXT = (
    "The quick brown fox jumps over the lazy dog while deterministic language "
    "identification measures character n-gram rank distances across English text."
)


class TestMojibake(unittest.TestCase):
    def test_repairs_latin1_mojibake(self) -> None:
        self.assertEqual(fix_mojibake("schÃ¶n"), "schön")

    def test_clean_text_unchanged(self) -> None:
        self.assertEqual(fix_mojibake("Hello, world!"), "Hello, world!")

    def test_empty_string(self) -> None:
        self.assertEqual(fix_mojibake(""), "")

    def test_invalid_utf8_raises(self) -> None:
        with self.assertRaises(InvalidUtf8Error) as ctx:
            fix_mojibake(b"\xff\xfe")
        self.assertIsInstance(ctx.exception, ScrubbedError)
        self.assertEqual(ctx.exception.code, SCRUBBED_ERR_INVALID_UTF8)


class TestExtractMainContent(unittest.TestCase):
    def test_plain_text_extraction(self) -> None:
        out = extract_main_content(ARTICLE_HTML, markdown=False)
        self.assertIsNotNone(out)
        assert out is not None
        self.assertIn("substantial main article paragraph", out)

    def test_markdown_extraction_from_bytes(self) -> None:
        out = extract_main_content(ARTICLE_HTML.encode("utf-8"), markdown=True)
        self.assertIsNotNone(out)
        assert out is not None
        self.assertIn("# Deterministic Extraction", out)

    def test_abstention_returns_none(self) -> None:
        self.assertIsNone(extract_main_content(NAV_ONLY_HTML))
        self.assertIsNone(extract_main_content(NAV_ONLY_HTML, markdown=True))

    def test_oversize_html_raises_limit_error(self) -> None:
        oversize = b"<p>" + (b"a" * (1024 * 1024 + 64)) + b"</p>"
        with self.assertRaises(LimitError) as ctx:
            extract_main_content(oversize)
        self.assertEqual(ctx.exception.code, SCRUBBED_ERR_LIMIT)


class TestStructuredExtract(unittest.TestCase):
    def test_default_structured_extract(self) -> None:
        data = structured_extract(JOB_HTML)
        self.assertIsInstance(data, dict)
        self.assertIn("Systems Engineer", str(data))

    def test_custom_field_specs_list_of_dicts(self) -> None:
        specs = [
            {
                "name": "lot_id",
                "selector": "span.lot",
                "regex": r"Lot #(\d+)",
                "type": "text",
            }
        ]
        data = structured_extract(JOB_HTML.encode("utf-8"), field_specs=specs)
        self.assertIsInstance(data, dict)
        self.assertIn("Systems Engineer", str(data))
        self.assertIn("lot_id", str(data))
        self.assertIn("42", str(data))

    def test_custom_field_specs_json_str(self) -> None:
        specs_json = '[{"name":"lot_id","selector":"span.lot","regex":"Lot #(\\\\d+)","type":"text"}]'
        data = structured_extract(JOB_HTML, field_specs=specs_json)
        self.assertIsInstance(data, dict)
        self.assertIn("lot_id", str(data))

    def test_invalid_field_specs_raises_invalid_arg(self) -> None:
        with self.assertRaises(InvalidArgError) as ctx:
            structured_extract(JOB_HTML, field_specs="{not valid json")
        self.assertEqual(ctx.exception.code, SCRUBBED_ERR_INVALID_ARG)


class TestScanPii(unittest.TestCase):
    def test_report_mode_flags_without_modifying(self) -> None:
        text = "Contact alice@example.com for details."
        res = scan_pii(text, redact=False)
        self.assertIsInstance(res, PiiResult)
        unpacked_text, flagged = res
        self.assertTrue(flagged)
        self.assertEqual(unpacked_text, text)
        self.assertEqual(res.text, text)
        self.assertTrue(res.flagged)

    def test_redact_mode_redacts_pii(self) -> None:
        res = scan_pii("Email alice@example.com for details.", redact=True)
        self.assertTrue(res.flagged)
        self.assertNotIn("alice@example.com", res.text)

    def test_clean_text_not_flagged(self) -> None:
        res = scan_pii("No sensitive tokens appear in this sentence.", redact=True)
        self.assertFalse(res.flagged)
        self.assertEqual(res.text, "No sensitive tokens appear in this sentence.")

    def test_invalid_utf8_raises(self) -> None:
        with self.assertRaises(InvalidUtf8Error):
            scan_pii(b"\x80\xff")


class TestDetectLanguage(unittest.TestCase):
    def test_detects_english(self) -> None:
        self.assertEqual(detect_language(EN_TEXT), "en")

    def test_abstains_on_short_text(self) -> None:
        self.assertEqual(detect_language("hi"), "abstained")

    def test_invalid_utf8_raises(self) -> None:
        with self.assertRaises(InvalidUtf8Error):
            detect_language(b"\xff\xfe")


class TestThreadSafety(unittest.TestCase):
    def test_concurrent_calls_across_all_engines(self) -> None:
        def worker(idx: int) -> None:
            self.assertEqual(fix_mojibake("schÃ¶n"), "schön")
            md = extract_main_content(ARTICLE_HTML, markdown=(idx % 2 == 1))
            self.assertIsNotNone(md)
            self.assertIsNone(extract_main_content(NAV_ONLY_HTML))
            extracted = structured_extract(
                JOB_HTML,
                field_specs=[
                    {
                        "name": "lot_id",
                        "selector": "span.lot",
                        "regex": r"Lot #(\d+)",
                        "type": "text",
                    }
                ],
            )
            self.assertIn("lot_id", str(extracted))
            pii = scan_pii("Reach bob@example.com soon.", redact=True)
            self.assertTrue(pii.flagged)
            self.assertNotIn("bob@example.com", pii.text)
            self.assertEqual(detect_language(EN_TEXT), "en")

        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
            futures = [pool.submit(worker, i) for i in range(40)]
            for fut in concurrent.futures.as_completed(futures):
                fut.result()


class TestPublicExports(unittest.TestCase):
    def test_error_hierarchy(self) -> None:
        for cls in (
            scrubbed.InvalidArgError,
            scrubbed.InvalidUtf8Error,
            scrubbed.LimitError,
            scrubbed.ParseError,
            scrubbed.OomError,
            scrubbed.InitError,
            scrubbed.InternalError,
        ):
            self.assertTrue(issubclass(cls, ScrubbedError))


if __name__ == "__main__":
    unittest.main()
