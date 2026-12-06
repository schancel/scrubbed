import unittest
from generalization_uncertainty import family_rate_delta


class FamilyRateTests(unittest.TestCase):
    def test_no_positive_family(self):
        row = family_rate_delta({'a': {}}, {'a': {}}, 'hit', 'gold')
        self.assertEqual(row['uncertainty_status'], 'no-independent-labels')
        self.assertIsNone(row['paired_rate_delta'])

    def test_single_family_no_interval(self):
        row = family_rate_delta({'a': {'hit': 1, 'gold': 2}}, {'a': {'hit': 2, 'gold': 2}}, 'hit', 'gold')
        self.assertEqual(row['paired_rate_delta'], .5)
        self.assertIsNone(row['ci95'])
        self.assertEqual(row['positive_families'], 1)

    def test_paired_cluster_unequal_size(self):
        base = {'a': {'hit': 1, 'gold': 2}, 'b': {'hit': 6, 'gold': 8}}
        candidate = {'a': {'hit': 2, 'gold': 2}, 'b': {'hit': 6, 'gold': 8}}
        row = family_rate_delta(base, candidate, 'hit', 'gold')
        self.assertEqual(row['paired_rate_delta'], .1)
        self.assertEqual(row['ci95'], [0, .5])
        self.assertEqual(row, family_rate_delta(base, candidate, 'hit', 'gold'))

    def test_denominator_and_rate_invariants(self):
        with self.assertRaises(ValueError):
            family_rate_delta({'a': {'gold': 2}}, {'a': {'gold': 1}}, 'hit', 'gold')
        with self.assertRaises(ValueError):
            family_rate_delta({'a': {'gold': 2}}, {'a': {'gold': 2, 'hit': 3}}, 'hit', 'gold')


if __name__ == '__main__':
    unittest.main()
