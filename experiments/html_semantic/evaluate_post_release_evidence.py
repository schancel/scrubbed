"""Aggregate-only additional post-release source-labelled metrics."""
from collections import Counter
from urllib.parse import unquote
from evaluate_generalization_evidence import metrics as prior_metrics, checked_residual, format_of
from evaluate_structural_alignment import metrics as prior_structure_metrics, markdown_structure


def alternate_witness_metrics(case, docs):
    out = Counter()
    if 'alternate_representations' not in case:
        return out
    kinds = {'republish-control': 'republishControl', 'structured-news-body': 'structuredNewsBody',
             'structured-articleBody': 'structuredNewsBody'}
    eligible = Counter((kinds[g['kind']], g['source_payload'], g.get('payload_format'))
                       for g in case['alternate_representations'] if g.get('kind') in kinds and isinstance(g.get('source_payload'), str))
    for doc in docs:
        for rep in doc.get('alternate-representations:v1', {}).get('representations', []):
            key = (rep.get('kind'), rep.get('payload'), format_of(rep))
            if rep.get('sourceControlEvidence') == 'declaredUiControl':
                out['alternate_ui_records'] += 1
                out['alternate_ui_physical_owner'] += rep.get('sourceArticleRoot') is not None
                out['alternate_ui_protected_route'] += bool(rep.get('protectedRoutingEligible'))
            if not eligible[key] or checked_residual(rep) is None:
                continue
            eligible[key] -= 1
            # Witness nodes are runtime-asserted correspondence, not
            # independently source-annotated node correctness. Exact payload,
            # kind, format and valid complement are required before counting.
            for span in rep.get('paragraphSpans', []):
                if span.get('witnessNode') is not None:
                    out['alternate_exact_payload_witness_spans'] += 1
                    out['alternate_exact_payload_witness_bytes'] += span['end'] - span['begin']
            out['alternate_exact_payload_decoded_records'] += rep.get('comparisonMethod') == 'decodedSerializedText'
    return out


def evidence_metrics(case, row, root=None):
    out = Counter(prior_metrics(case, row, root))
    docs = row.get('documents', [])
    out.update(alternate_witness_metrics(case, docs))
    if 'meaningful_lazy_images' in case.get('structure', {}):
        expected = Counter((v['raw_src'], v['meaningful_src'])
                           for v in case['structure']['meaningful_lazy_images'])
        observed = Counter((v.get('placeholder'), v.get('target'))
                           for d in docs for v in d.get('ownership-region:v1', {}).get('lazyImageReferences', []))
        out['lazy_source_reference'] = sum(expected.values())
        out['lazy_source_exact'] = sum((expected & observed).values())
        out['lazy_source_emitted'] = sum(observed.values())
        out['lazy_source_unmatched'] = sum((observed - expected).values())
    return out


def structure_metrics(gold, markdown):
    out = Counter(prior_structure_metrics(gold, markdown))
    if not any('meaningful_lazy_images' in doc for doc in gold):
        return out
    expected = Counter(unquote(g['meaningful_src']) for doc in gold for g in doc.get('meaningful_lazy_images', []))
    observed = Counter(markdown_structure(markdown)['images'])
    out['meaningful_lazy_images_reference'] = sum(expected.values())
    out['meaningful_lazy_images_exact'] = sum((expected & observed).values())
    return out
