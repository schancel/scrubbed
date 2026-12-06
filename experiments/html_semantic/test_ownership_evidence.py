import unittest
from evaluate_ownership_evidence import metrics


class EvidenceMetricsTests(unittest.TestCase):
    def test_alternate_requires_corresponding_payload_and_unique_assignment(self):
        payload='<p>A cat.</p><p>Some independent material.</p>'
        case={'alternate_representations':[{'kind':'republish-control','source_payload':payload,
            'source_text':'A cat.\n\nSome independent material.','residual_paragraphs':['Some independent material.']}]}
        rep={'kind':'republishControl','payload':payload,'paragraphSpans':[{'begin':0,'end':13,'witnessNode':4}], 'uncorroboratedRanges':[{'begin':13,'end':len(payload)}]}
        result=metrics(case,{'documents':[{'type':'article','alternate-representations:v1':{'representations':[rep,rep]}}]})
        self.assertEqual(result['alternate_expected'],1)
        self.assertEqual(result['alternate_emitted'],2)
        self.assertEqual(result['alternate_payload_exact'],1)
        self.assertEqual(result['alternate_unmatched_emitted'],1)
        self.assertEqual(result['alternate_residual_exact'],1)

    def test_invalid_utf8_span_cannot_earn_residual(self):
        payload='<p>été</p>'
        case={'alternate_representations':[{'kind':'republish-control','source_payload':payload,
            'source_text':'été','residual_paragraphs':['été']}]}
        rep={'kind':'republishControl','payload':payload,'uncorroboratedRanges':[{'begin':4,'end':len(payload.encode())}]}
        result=metrics(case,{'documents':[{'type':'article','alternate-representations:v1':{'representations':[rep]}}]})
        self.assertEqual(result['alternate_invalid_ranges'],1)
        self.assertEqual(result['alternate_residual_exact'],0)

    def test_contradictory_full_payload_residual_not_credited(self):
        payload='<p>A cat.</p><p>Independent material.</p>'
        case={'alternate_representations':[{'kind':'republish-control','source_payload':payload,
            'source_text':'A cat.\n\nIndependent material.','residual_paragraphs':['Independent material.']}]}
        rep={'kind':'republishControl','payload':payload,
            'paragraphSpans':[{'begin':0,'end':13,'witnessNode':4}],
            'uncorroboratedRanges':[{'begin':0,'end':len(payload)}]}
        result=metrics(case,{'documents':[{'type':'article','alternate-representations:v1':{'representations':[rep]}}]})
        self.assertEqual(result['alternate_invalid_ranges'],1)
        self.assertEqual(result['alternate_residual_exact'],0)

    def test_residual_false_known_corroboration_counted(self):
        payload='<p>A cat.</p><p>Independent material.</p>'
        case={'alternate_representations':[{'kind':'republish-control','source_payload':payload,
            'source_text':'A cat.\n\nIndependent material.','residual_paragraphs':['Independent material.']}]}
        rep={'kind':'republishControl','payload':payload,'paragraphSpans':[],
            'uncorroboratedRanges':[{'begin':0,'end':len(payload)}]}
        result=metrics(case,{'documents':[{'type':'article','alternate-representations:v1':{'representations':[rep]}}]})
        self.assertEqual(result['alternate_invalid_ranges'],0)
        self.assertEqual(result['alternate_false_known_residuals'],1)

    def test_one_merged_document_cannot_match_two_regions(self):
        case={'ownership_regions':[{'role':'editorial','block_texts':['First independent article.']},
                                    {'role':'editorial','block_texts':['Second independent article.']}]}
        result=metrics(case,{'documents':[{'type':'article','text':'First independent article. Second independent article.'}]})
        self.assertEqual(result['editorial_regions_expected'],2)
        self.assertEqual(result['editorial_regions_content_corresponding'],1)
        self.assertEqual(result['editorial_blocks_exact'],1)

    def test_graph_modified_cannot_match_by_matching_metadata_alone(self):
        case={'documents':[{'type':'discussion','replies':[{'text':'A small toy train moves quickly','modified_timestamp':'2026-01-01'}]}]}
        result=metrics(case,{'documents':[{'type':'discussion','discussion-graph:v1':{'vertices':[
            {'body':'Very different editorial prose','modified':{'value':'2026-01-01'}},
            {'body':'A small toy train moves quickly','modified':{'value':'2026-01-02'}}]}}]})
        self.assertEqual(result['graph_modified_exact'],0)
        self.assertEqual(result['graph_modified_wrong'],1)

if __name__=='__main__':unittest.main()
