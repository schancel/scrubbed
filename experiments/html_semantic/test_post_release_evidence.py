import unittest
from evaluate_post_release_evidence import alternate_witness_metrics, structure_metrics

class PostEvidence(unittest.TestCase):
    def test_source_corresponding_ranges_only_once(self):
        case={'alternate_representations':[{'kind':'republish-control','source_payload':'abc def','payload_format':'plainText'}]}
        rep={'kind':'republishControl','payload':'abc def','payloadFormat':'plainText','paragraphSpans':[{'begin':0,'end':3,'witnessNode':1}], 'uncorroboratedRanges':[{'begin':3,'end':7}]}
        docs=[{'alternate-representations:v1':{'representations':[rep,rep]}}]
        observed=alternate_witness_metrics(case,docs)
        self.assertEqual(observed['alternate_exact_payload_witness_spans'],1)
        self.assertEqual(observed['alternate_exact_payload_witness_bytes'],3)
        self.assertEqual(alternate_witness_metrics({},docs),{})
        wrong={'alternate-representations:v1':{'representations':[{**rep,'kind':'structuredNewsBody'}]}}
        self.assertEqual(alternate_witness_metrics(case,[wrong])['alternate_exact_payload_witness_spans'],0)
    def test_meaningful_image_separate_raw_gold_count(self):
        gold={'images':[{'src':'data:image/svg+xml;base64,raw'}], 'meaningful_lazy_images':[{'meaningful_src':'https://example.test/a.jpg'}]}
        observed=structure_metrics([gold],'![Picture](https://example.test/a.jpg)')
        self.assertEqual(observed['meaningful_lazy_images_reference'],1)
        self.assertEqual(observed['meaningful_lazy_images_exact'],1)
        self.assertEqual(observed['images_exact'],0)

if __name__=='__main__':unittest.main()
