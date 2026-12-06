import unittest
from evaluate_parallel_metadata import equivalent_date,field_counts

class MetadataEvaluation(unittest.TestCase):
    def test_iso_day_is_comparable_not_literal(self):
        v=field_counts(dict(language='en',metadata=dict(publish_date='2026-03-20T10:11:12Z')),
                       dict(publish_date='2026-03-20'))
        self.assertEqual(v['publish_date:literal_exact'],0)
        self.assertEqual(v['publish_date:day_comparable'],1)
        self.assertEqual(v['publish_date:day_exact'],1)
        self.assertEqual(v['publish_date:incorrect_present'],0)
    def test_unknown_is_not_negative(self):
        v=field_counts(dict(metadata=dict(author=None),metadata_explicit_absent=['modified_date']),
                       dict(author='X',modified_date='2026-01-02'))
        self.assertNotIn('author:known',v)
        self.assertEqual(v['modified_date:false_present_when_absent'],1)
    def test_role_separation(self):
        v=field_counts(dict(language='en',metadata=dict(publish_date='2026-03-20',modified_date='2026-03-21')),
                       dict(publish_date='2026-03-21',modified_date=''))
        self.assertEqual(v['publish_date:incorrect_present'],1)
        self.assertEqual(v['modified_date:present'],0)
    def test_ambiguous_calendar_refused(self):
        self.assertEqual(equivalent_date('03/04/2026','2026-03-04','en'),(False,False))
    def test_literal_alias_language(self):
        v=field_counts(dict(metadata=dict(language='en-US')),dict(declared_language='en-us'))
        self.assertEqual(v['language:literal_exact'],0)
        self.assertEqual(v['language:normalized_exact'],1)
        self.assertEqual(v['language:incorrect_present'],0)
    def test_strict_literal_vs_normalized_space(self):
        v=field_counts(dict(metadata=dict(title='A  B')),dict(title='A B'))
        self.assertEqual(v['title:literal_exact'],0)
        self.assertEqual(v['title:normalized_exact'],1)
        self.assertEqual(v['title:incorrect_present'],0)
    def test_invalid_iso_clock_not_inferred(self):
        self.assertEqual(equivalent_date('2026-01-01T99:99:99Z','2026-01-01','en'),(False,False))

    def test_invalid_iso_offset_not_inferred(self):
        for offset in ('+00:99','+12:60','+24:00'):
            self.assertEqual(equivalent_date('2026-01-01T10:11:12'+offset,'2026-01-01','en'),(False,False))
