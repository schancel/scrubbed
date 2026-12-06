"""Publisher-family paired uncertainty for annotated evidence rates.

No labels, URLs or raw cases are needed: input consists only of the
previous reviewed evaluator's pseudonymous per-family count rows.
"""
from __future__ import annotations

from collections import defaultdict
import random

RATES = {
    'ownership-evidence': (
        ('editorial_blocks_exact', 'editorial_blocks_expected'),
        ('editorial_regions_content_corresponding', 'editorial_regions_expected'),
        ('alternate_corresponding', 'alternate_expected'),
        ('alternate_payload_exact', 'alternate_expected'),
        ('alternate_text_exact', 'alternate_expected'),
        ('alternate_format_exact', 'alternate_format_known'),
        ('alternate_residual_exact', 'alternate_residual_expected'),
        ('graph_body_corresponding', 'graph_vertices_expected'),
        ('graph_exact_body', 'graph_vertices_expected'),
        ('graph_explicit_body_exact', 'graph_vertices_expected'),
        ('graph_parent_exact', 'graph_parent_known'),
        ('graph_author_exact', 'graph_author_known'),
        ('graph_posted_exact', 'graph_posted_known'),
        ('graph_modified_exact', 'graph_modified_known'),
    ),
    'projection-evidence': (
        ('source_full_grid_exact', 'table_reference'),
        ('source_span_exact', 'source_anchor_reference'),
        ('cell_anchor_exact', 'cell_reference'),
        ('table_grid_exact', 'table_reference'),
    ),
    'structure': (
        ('headings_exact', 'headings_reference'), ('paragraphs_exact', 'paragraphs_reference'),
        ('captions_exact', 'captions_reference'), ('images_exact', 'images_reference'),
        ('list_items_exact', 'list_items_reference'), ('quotes_exact', 'quotes_reference'),
        ('cell_anchor_exact', 'cell_reference'), ('table_grid_exact', 'table_reference'),
    ),
    'metadata': tuple((f'{key}:normalized_exact', f'{key}:known') for key in
                      ('title', 'author', 'canonical_url', 'publisher', 'site_name', 'language'))
                + tuple((f'{key}:day_exact', f'{key}:known') for key in ('publish_date', 'modified_date')),
}


def family_rate_delta(base, candidate, numerator, denominator, draws=2000):
    if base.keys() != candidate.keys():
        raise ValueError('paired family cohort differs')
    values = []
    for family, b in sorted(base.items()):
        c = candidate[family]
        n = b.get(denominator, 0)
        if n != c.get(denominator, 0):
            raise ValueError('independent baseline/candidate denominator differs')
        if n:
            before, after = b.get(numerator, 0), c.get(numerator, 0)
            if not (0 <= before <= n and 0 <= after <= n):
                raise ValueError('rate numerator exceeds independent denominator')
            values.append((before, after, n))
    den = sum(n for _, _, n in values)
    before = sum(b for b, _, _ in values)
    after = sum(c for _, c, _ in values)
    out = dict(numerator=numerator, denominator=denominator, labels=den,
               positive_families=len(values), prior_exact=before, candidate_exact=after,
               paired_rate_delta=(after - before) / den if den else None, ci95=None)
    if not values:
        out['uncertainty_status'] = 'no-independent-labels'
    elif len(values) == 1:
        out['uncertainty_status'] = 'one-positive-family-not-identifiable'
    else:
        rng = random.Random(20261205)
        samples = []
        for _ in range(draws):
            selected = rng.choices(values, k=len(values))
            samples.append(sum(c - b for b, c, _ in selected) / sum(n for _, _, n in selected))
        samples.sort()
        out.update(ci95=[samples[int(.025 * draws)], samples[int(.975 * draws) - 1]], draws=draws,
                   uncertainty_status='paired-family-bootstrap-descriptive')
    return out


def evidence_uncertainty(rows):
    families = defaultdict(lambda: defaultdict(dict))
    for row in rows:
        channel, label, group = row.get('channel'), row.get('mode'), row.get('group', '')
        if channel in RATES and label and group.startswith('family:'):
            if group in families[channel][label]:
                raise ValueError('duplicate aggregate family')
            families[channel][label][group] = row
    for channel, labels in sorted(families.items()):
        for label, candidate in sorted(labels.items()):
            if label == 'prior':
                continue
            for numerator, denominator in RATES[channel]:
                yield dict(channel=channel, group='all', pair=['prior', label], **family_rate_delta(
                    labels['prior'], candidate, numerator, denominator))
