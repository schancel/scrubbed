"""Synthetic regression fixtures for the evaluation-only date normalizer."""
import unittest

from evaluate_locale_dates import gold_date


class GoldDateTests(unittest.TestCase):
    def test_explicit_gregorian_formats(self):
        for value, lang in [
            ("31.12.2024 в 12:34", "ru"),
            ("31 декабря 2024, 09:01", "ru"),
            ("09:01 — 31 декабря 2024", "ru"),
            ("2024年12月31日 12時34分", "ja"),
            ("December 31, 2024", "so"),
            ("31st Dec, 2024", "sw"),
            ("دسامبر ۳۱, ۲۰۲۴", "fa"),
            ("۱۱ جدی ۱۴۰۳ - Dec 31, 2024", "fa"),
            ("31/12/2024", "sw"),
            ("12/31/2024", "ur"),
            ("2024-12-31", "fa"),
        ]:
            with self.subTest(value=value, lang=lang):
                self.assertEqual(gold_date(value, lang), ("2024-12-31", "comparable"))

    def test_excluded_labels(self):
        for value, lang in [
            ("31 декабря", "ru"),
            ("2024-02-30", "ru"),
            ("2024-01-01 – 2024-01-02", "ru"),
            ("12/03/2024", "ru"),
            ("۱۴۰۳-۱۰-۱۱", "fa"),
            ("۱۱ جدی ۱۴۰۳", "fa"),
            ("令和6年12月31日", "ja"),
            ("2024年12月31日 25時34分", "ja"),
            ("unknown", "so"),
        ]:
            with self.subTest(value=value, lang=lang):
                self.assertIsNone(gold_date(value, lang)[0])

    def test_leap_and_missing(self):
        self.assertEqual(gold_date("29 февраля 2024", "ru")[0], "2024-02-29")
        self.assertIsNone(gold_date("29 февраля 2023", "ru")[0])
        self.assertEqual(gold_date("", "ru"), (None, "missing"))


if __name__ == "__main__":
    unittest.main()
