import unittest
from evaluate_ownership_projection import evidence_metrics, source_evidence, gold_grid

class SourceProjectionTest(unittest.TestCase):
    def test_complete_merged_anchor(self):
        gold={'tables':[{'rows':[[{'row':0,'column':0,'text':'Head','rowspan':2,'colspan':1,'header':True},{'row':0,'column':1,'text':'Hours','rowspan':1,'colspan':1,'header':True}],[{'row':1,'column':1,'text':'10:00','rowspan':1,'colspan':1,'header':False}]]}]}
        def anchor(r,c,text,rs=1,header=False):
            return {'row':r,'column':c,'text':text,'declaredRowSpan':rs,'declaredColumnSpan':1,'header':header}
        evidence={'tables':[{'status':'complete','rows':2,'columns':2,'anchors':[anchor(0,0,'Head',2,True),anchor(0,1,'Hours',header=True),anchor(1,1,'10:00')]}]}
        m=evidence_metrics(gold,evidence)
        self.assertEqual((m['table_corresponding'],m['cell_anchor_exact'],m['source_span_exact'],m['source_full_grid_exact']),(1,3,3,1))
        evidence['tables'][0]['anchors'][0]['declaredRowSpan']=1
        m=evidence_metrics(gold,evidence)
        self.assertEqual((m['cell_anchor_exact'],m['source_span_exact'],m['source_full_grid_exact']),(3,2,0))
        evidence['tables'][0]['status']='incomplete'
        m=evidence_metrics(gold,evidence)
        self.assertEqual(m['table_corresponding'],1)
        self.assertEqual(m['source_grid_unknown'],1)
        self.assertEqual(m['cell_corresponding'],3)
        self.assertEqual(m['cell_anchor_exact'],0)
        self.assertEqual(m['source_span_exact'],0)

    def test_correspondence_not_count(self):
        gold={'tables':[{'rows':[[{'row':0,'column':0,'text':'Unrelated','header':False}]]}]}
        evidence={'tables':[{'status':'complete','rows':1,'columns':1,'anchors':[{'row':0,'column':0,'text':'Different','declaredRowSpan':1,'declaredColumnSpan':1,'header':False}]}]}
        m=evidence_metrics(gold,evidence)
        self.assertEqual(m['table_output'],1); self.assertEqual(m['table_reference'],1)
        self.assertEqual(m['table_corresponding'],0)
        self.assertEqual(m['source_span_exact'],0)

    def test_duplicate_complete_anchor_rejected(self):
        a={'row':0,'column':0,'text':'same','declaredRowSpan':1,'declaredColumnSpan':1,'header':False}
        with self.assertRaises(ValueError):
            source_evidence({'status':'complete','rows':1,'columns':1,'anchors':[a,a]})

if __name__=='__main__': unittest.main()
