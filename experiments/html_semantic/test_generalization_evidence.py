import unittest
from evaluate_generalization_evidence import metrics


class GeneralizationEvidenceTests(unittest.TestCase):
    def test_plain_alt_does_not_parse_literal_tags_or_discard_residual(self):
        body='A literal <weather> note.'
        case={'alternate_representations':[{'kind':'republish-control','source_payload':body,'source_text':body,'payload_format':'plainText','residual_paragraphs':[body]}]}
        rep={'kind':'republishControl','payloadFormat':'plainText','payload':body,'paragraphSpans':[],'uncorroboratedRanges':[{'begin':0,'end':len(body.encode())}]}
        def score(x):
            return metrics(case,{'documents':[{'type':'article','alternate-representations:v1':{'representations':[x]}}]})
        self.assertEqual(score(rep)['alternate_residual_exact'],1)
        self.assertEqual(score(rep)['alternate_format_exact'],1)
        bad={**rep,'payloadFormat':'htmlFragment'}
        self.assertEqual(score(bad)['alternate_payload_exact'],1)
        self.assertEqual(score(bad)['alternate_text_exact'],0)
        self.assertEqual(score(bad)['alternate_format_wrong'],1)
        self.assertEqual(score(bad)['alternate_residual_exact'],0)

    def test_corrobated_source_denominator_independent_of_emission(self):
        first = 'First witnessed paragraph.'
        residual = 'A separate correction.'
        body = first + '\n\n' + residual
        case = {'alternate_representations': [{'kind': 'republish-control', 'source_payload': body,
                'source_text': body, 'payload_format': 'plainText', 'residual_paragraphs': [residual]}]}
        omitted = metrics(case, {'documents': []})
        self.assertEqual(omitted['alternate_known_corroborated_expected'], 1)
        self.assertEqual(omitted['alternate_known_corroborated_scored'], 0)
        # Entire payload is unresolved; one expected known chunk falsely
        # remains in the conservative complement, not a unique claim.
        rep = {'kind': 'republishControl', 'payloadFormat': 'plainText', 'payload': body,
               'paragraphSpans': [], 'uncorroboratedRanges': [{'begin': 0, 'end': len(body.encode())}]}
        emitted = metrics(case, {'documents': [{'type': 'article',
            'alternate-representations:v1': {'representations': [rep]}}]})
        self.assertEqual(emitted['alternate_known_corroborated_expected'], 1)
        self.assertEqual(emitted['alternate_known_corroborated_scored'], 1)
        self.assertEqual(emitted['alternate_false_known_residuals'], 1)
        self.assertEqual(emitted['alternate_residual_exact'], 1)

    def test_plain_bad_complement_invalid_even_with_exact_bytes(self):
        payload='Météo <weather>'
        rep={'kind':'republishControl','payloadFormat':'plainText','payload':payload,'paragraphSpans':[{'begin':1,'end':2,'witnessNode':4}],'uncorroboratedRanges':[{'begin':0,'end':len(payload.encode())}]}
        case={'alternate_representations':[{'kind':'republish-control','source_payload':payload,'source_text':payload,'payload_format':'plainText','residual_paragraphs':[payload]}]}
        score=metrics(case,{'documents':[{'type':'article','alternate-representations:v1':{'representations':[rep]}}]})
        self.assertEqual(score['alternate_invalid_ranges'],1)
        self.assertEqual(score['alternate_residual_exact'],0)

    def test_graph_counts_identity_and_unknown_parent_separately(self):
        first='A toy train moves down the platform.'
        second='A wooden wagon travels to the depot.'
        case={'discussion_scope':'complete-visible-capture','documents':[{'type':'discussion','replies':[
            {'id':'post-a','text':first,'author_known':True,'author':'A','parent_known':True,'parent_id':None},
            {'id':'post-b','text':second,'author_known':True,'author':'B','parent_known':True,'parent_id':'post-a','modified_timestamp_known':True,'modified_timestamp':'2026-01-02'}]}]}
        a={'sourceRoot':10,'body':'chrome '+first,'explicitBody':first,'parentOrdinal':None,'parentEvidence':'unknown','author':{'value':'A'}}
        b={'sourceRoot':20,'body':second,'parentOrdinal':0,'parentEvidence':'explicitId','author':{'value':'B'},'modified':{'value':'2026-01-02'}}
        def score(vertices):
            return metrics(case,{'documents':[{'type':'discussion','discussion-graph:v1':{'vertices':vertices}}]})
        good=score([a,b])
        self.assertEqual(good['graph_body_corresponding'],2)
        self.assertEqual(good['graph_exact_body'],2)
        self.assertEqual(good['graph_legacy_body_exact'],1)
        self.assertEqual(good['graph_parent_exact'],2)
        self.assertEqual(good['graph_modified_exact'],1)
        invalid=score([a,{**b,'parentOrdinal':1}])
        self.assertEqual(invalid['graph_invalid_threads'],1)
        self.assertEqual(invalid['graph_parent_exact'],0)
        self.assertEqual(invalid['graph_modified_exact'],1)  # topology is separate from date/body truth

    def test_metadata_only_not_body_identity(self):
        case={'discussion_scope':'complete-visible-capture','documents':[{'type':'discussion','replies':[
            {'id':'r','text':'Several students visited the town library','modified_timestamp_known':True,'modified_timestamp':'2026-01-01'}]}]}
        row={'documents':[{'type':'discussion','discussion-graph:v1':{'vertices':[{'sourceRoot':1,'body':'A totally different sports report','parentOrdinal':None,'parentEvidence':'unknown','modified':{'value':'2026-01-01'}}]}}]}
        self.assertEqual(metrics(case,row)['graph_modified_exact'],0)
        self.assertEqual(metrics(case,row)['graph_unmatched_vertices'],1)

    def test_unknown_scope_no_false_expected_counts(self):
        row={'documents':[{'type':'article','alternate-representations:v1':{'representations':[{'kind':'republishControl','payload':'text'}]}}]}
        r=metrics({},row)
        self.assertNotIn('alternate_expected',r)
        self.assertNotIn('graph_vertices',r)


if __name__=='__main__':
    unittest.main()
