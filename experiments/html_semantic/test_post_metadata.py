from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase
from unittest.mock import patch
import json

from evaluate_post_metadata import evaluate


class PostMetadataTests(TestCase):
    def test_previous_and_default_profile_parity_enforced_separately(self):
        with TemporaryDirectory() as td:
            manifest = Path(td) / 'manifest.json'
            manifest.write_text(json.dumps([
                {'partition': 'dev', 'language': 'en', 'publisher_family': 'private-family',
                 'metadata': {'author': 'Source writer'}},
            ]))
            absent = [{'author': '', '_status': 'emitted'}]
            positive = [{'author': 'Source writer', '_status': 'emitted'}]
            with patch('evaluate_post_metadata.native',
                       side_effect=[absent, absent, absent, absent, positive]) as native:
                rows = evaluate([manifest], 'base', 'candidate', 'dev')
                flags = [c.args[1] for c in native.call_args_list]
                self.assertTrue(flags[0]['reconcile-source-evidence'])
                self.assertNotIn('reconcile-owned-metadata', flags[0])
                self.assertEqual(flags[0], flags[1])
                self.assertEqual(flags[2], {})
                self.assertEqual(flags[3], {})
                self.assertTrue(flags[4]['reconcile-owned-metadata'])
            aggregate = {r['mode']: r for r in rows if r['group'] == 'all'}
            self.assertEqual(aggregate['paired']['default_identical'], 1)
            self.assertEqual(aggregate['paired']['previous_profile_identical'], 1)
            self.assertEqual(aggregate['paired']['author:normalized_exact:gain'], 1)
            self.assertNotIn('private-family', json.dumps(rows))
            with patch('evaluate_post_metadata.native', side_effect=[absent, positive]):
                with self.assertRaisesRegex(ValueError, 'previous opt-in profile'):
                    evaluate([manifest], 'base', 'candidate', 'dev')
            with patch('evaluate_post_metadata.native',
                       side_effect=[absent, absent, absent, positive, positive]):
                with self.assertRaisesRegex(ValueError, 'default metadata profile'):
                    evaluate([manifest], 'base', 'candidate', 'dev')
