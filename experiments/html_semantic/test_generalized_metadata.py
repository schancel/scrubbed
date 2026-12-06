from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase
from unittest.mock import patch
import hashlib
import json

from evaluate_generalized_metadata import evaluate, native


class GeneralizedMetadataTests(TestCase):
    def test_default_parity_and_known_metadata_on_quarantine(self):
        with TemporaryDirectory() as td:
            manifest = Path(td) / 'manifest.json'
            cases = [
                {'partition': 'dev', 'language': 'fa', 'publisher_family': 'private-name',
                 'metadata': {'title': 'Title', 'publish_date': '2024-02-03T01:23:45Z'}},
                {'partition': 'dev', 'language': 'ar', 'publisher_family': 'second-family',
                 'metadata': {'title': 'Other title'}},
            ]
            manifest.write_text(json.dumps(cases))
            prior = [{'title': 'Decorated Title', 'publish_date': '2024-02-03', '_status': 'emitted'},
                     {'_status': 'not-emitted'}]
            candidate = [{'title': 'Title', 'publish_date': '2024-02-03', '_status': 'emitted'},
                         {'_status': 'not-emitted'}]
            with patch('evaluate_generalized_metadata.native', side_effect=[prior, prior, candidate]):
                rows = evaluate([manifest], 'reference', 'candidate', 'dev')
            all_rows = {r['mode']: r for r in rows if r['group'] == 'all'}
            self.assertEqual(all_rows['reference']['title:incorrect_present'], 1)
            self.assertEqual(all_rows['candidate']['title:known'], 2)
            self.assertEqual(all_rows['candidate']['title:normalized_exact'], 1)
            self.assertEqual(all_rows['candidate']['not_emitted'], 1)
            self.assertEqual(all_rows['candidate']['publish_date:literal_exact'], 0)
            self.assertEqual(all_rows['candidate']['publish_date:day_exact'], 1)
            self.assertEqual(all_rows['paired']['default_identical'], 2)
            self.assertNotIn('private-name', json.dumps(rows))
            with patch('evaluate_generalized_metadata.native', side_effect=[prior, candidate, candidate]):
                with self.assertRaisesRegex(ValueError, 'disabled option changed'):
                    evaluate([manifest], 'reference', 'candidate', 'dev')

    def test_private_input_hash_guard_and_exclusive_final_boundary(self):
        with TemporaryDirectory() as td:
            root = Path(td).resolve()
            fixture = root / 'source.html'
            fixture.write_bytes(b'<html>test</html>')
            c = {'partition': 'dev', 'path': 'source.html', 'sha256': 'wrong', 'url': 'https://example.invalid'}
            with self.assertRaisesRegex(ValueError, 'hash mismatch'):
                native('binary', {}, [c], root, root)
            c['sha256'] = hashlib.sha256(fixture.read_bytes()).hexdigest()
            c['partition'] = 'final'
            manifest = root / 'manifest.json'
            manifest.write_text(json.dumps([c]))
            with patch('evaluate_generalized_metadata.native') as run:
                with self.assertRaisesRegex(ValueError, 'final forbidden'):
                    evaluate([manifest], 'reference', 'candidate', 'final')
                run.assert_not_called()
