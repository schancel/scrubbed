from unittest import TestCase

from audit_post_metadata_source_roles import explicit_labels


class SourceRoleAuditTests(TestCase):
    def test_publication_actor_labels_require_unique_head_role_and_exact_identity(self):
        article = b'<script type="application/ld+json">{"@type":"Article","publisher":{"@id":"#org"}}</script>'
        org = b'<script type="application/ld+json">{"@type":"Organization","@id":"#org","name":"Publisher"}</script>'
        self.assertEqual(explicit_labels(b'<head>' + article + org + b'</head>'),
                         {'cross_head_publisher': 'Publisher'})
        self.assertEqual(explicit_labels(b'<head>' + article + b'</head><body>' + org + b'</body>'), {})
        duplicate = b'<script type="application/ld+json">{"@type":"Organization","@id":"#org","name":"Another publisher"}</script>'
        self.assertEqual(explicit_labels(b'<head>' + article + org + duplicate + b'</head>'), {})
        other = b'<script type="application/ld+json">{"@type":"Article"}</script>'
        self.assertEqual(explicit_labels(b'<head>' + article + org + other + b'</head>'), {})
        foreign = b'<script type="application/ld+json">{"@context":"https://foreign.invalid","@type":"Organization","@id":"#org","name":"Foreign"}</script>'
        self.assertEqual(explicit_labels(b'<head>' + article + foreign + b'</head>'), {})

    def test_dublin_core_labels_separate_explicit_empty_and_identity_only(self):
        self.assertEqual(explicit_labels(b'<head><meta name="DC.Publisher" content="Publisher"></head>'),
                         {'dc_publisher': 'Publisher'})
        self.assertEqual(explicit_labels(b'<head><meta name="DC.Publisher" content=""></head>'),
                         {'dc_publisher_empty': ''})
        self.assertEqual(explicit_labels(b'<head><meta name="DC.Publisher" content="https://example.invalid/id"></head>'), {})
        self.assertEqual(explicit_labels(b'<head><meta name="DC.Publisher" itemprop="author" content="Writer"></head>'), {})
        self.assertEqual(explicit_labels(b'<head><meta name="DC.Publisher" content="Author"><meta name="DC.Publisher" content="Other"></head>'), {})
