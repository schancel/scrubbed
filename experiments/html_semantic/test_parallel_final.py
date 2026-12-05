import tempfile,unittest,json,hashlib,os,importlib.util
from pathlib import Path
from unittest.mock import patch
from run_parallel_final import verified_cohorts,summarize_cohorts,admit,validate_plan,BASE,PRIOR,REQUIRED_MODES,metadata_delta,structures,authored_smoke

def digest(b):return hashlib.sha256(b).hexdigest()

class FinalGate(unittest.TestCase):
    def fixture(self,root):
        root=Path(root); html=b'<article><p>Authored test.</p></article>'; text=b'Authored test.'
        (root/'a.html').write_bytes(html);(root/'a.txt').write_bytes(text)
        case=dict(partition='final',split='heldout',registrable_domain='test.invalid',publisher_family='test.invalid',
            path='a.html',gold='a.txt',sha256=digest(html),reference_sha256=digest(text),url='https://test.invalid/a',language='en')
        raw=json.dumps([case]).encode();m=root/'manifest.json';m.write_bytes(raw)
        p=root/'cohorts.json';p.write_text(json.dumps([dict(name='test',kind='editorial',manifest_sha256=digest(raw),manifest=str(m))]))
        return p,{'test':('editorial',digest(raw))}
    def test_verified_exact_content_and_shape(self):
        with tempfile.TemporaryDirectory() as t:
            p,e=self.fixture(t);v=verified_cohorts(p,e)
            self.assertEqual(summarize_cohorts(v)['test']['pages'],1)
            (Path(t)/'a.txt').write_text('tampered')
            with self.assertRaises(ValueError):verified_cohorts(p,e)
    def test_admission_key_ignores_order_and_relocation(self):
        with tempfile.TemporaryDirectory() as t:
            admit(dict(input_seals=['a','b']),Path(t))
            with self.assertRaises(FileExistsError):admit(dict(input_seals=['b','a'],other_path='copy'),Path(t))
    def test_unsealed_manifest_rejected(self):
        with tempfile.TemporaryDirectory() as t:
            p,e=self.fixture(t)
            m=Path(t)/'manifest.json';m.write_bytes(m.read_bytes()+b' ')
            with self.assertRaises(ValueError):verified_cohorts(p,e)
    def test_plan_rejects_wrong_refs_and_options(self):
        modes={k:{'commit':PRIOR,'split':True} for k in REQUIRED_MODES}
        modes['legacy']=dict(commit=BASE,split=False)
        plan={'modes':modes,'structure_evaluator_commit':PRIOR}
        with patch('run_parallel_final.pin',side_effect=lambda x:x), patch('run_parallel_final.git',return_value=''):
            self.assertEqual(validate_plan(plan),modes)
            modes['prior']['editorial_options']={'bad':True}
            with self.assertRaises(ValueError):validate_plan(plan)
    def test_combined_and_lane_flags_locked(self):
        modes={k:{'commit':PRIOR,'split':True} for k in REQUIRED_MODES}
        modes['legacy']=dict(commit=BASE,split=False)
        plan={'modes':modes,'structure_evaluator_commit':PRIOR}
        with patch('run_parallel_final.pin',side_effect=lambda x:x), patch('run_parallel_final.git',return_value=''):
            modes['combined-default']['split']=False
            with self.assertRaises(ValueError):validate_plan(plan)
            modes['combined-default']['split']=True
            modes['article-only']['metadata_options']={'context':True}
            with self.assertRaises(ValueError):validate_plan(plan)
            modes['article-only']['metadata_options']={}
            modes['metadata-only']['metadata_options']={'context':True}
            with self.assertRaises(ValueError):validate_plan(plan)
            modes['combined']['metadata_options']={'context':True}
            self.assertEqual(validate_plan(plan),modes)
    def test_combined_split_propagates_approved_renderer_options_only(self):
        modes={k:{'commit':PRIOR,'split':True} for k in REQUIRED_MODES}
        modes['legacy']=dict(commit=BASE,split=False)
        plan={'modes':modes,'structure_evaluator_commit':PRIOR}
        structural={'gfm-headerless-tables':True,'gfm-table-spans':True,'preserve-join-controls':True}
        modes['structure-only']['editorial_options']=structural.copy()
        modes['combined']['editorial_options']=structural.copy()
        with patch('run_parallel_final.pin',side_effect=lambda x:x), patch('run_parallel_final.git',return_value=''):
            with self.assertRaises(ValueError):validate_plan(plan)
            modes['combined']['discussion_options']=structural.copy()
            self.assertEqual(validate_plan(plan),modes)
            modes['combined']['discussion_options']['extra']=True
            with self.assertRaises(ValueError):validate_plan(plan)
            del modes['combined']['discussion_options']['extra']
            modes['structure-only']['discussion_options']=structural.copy()
            with self.assertRaises(ValueError):validate_plan(plan)
    @unittest.skipUnless(os.environ.get('SCRUBD_PARALLEL_AUTHORED_PROBE') and os.environ.get('SCRUBD_PARALLEL_STRUCTURE_EVALUATOR'),'native authored smoke requires reviewed binary/evaluator')
    def test_authored_native_complete_campaign(self):
        evaluator=Path(os.environ['SCRUBD_PARALLEL_STRUCTURE_EVALUATOR'])
        spec=importlib.util.spec_from_file_location('frozen_structural',evaluator)
        mod=importlib.util.module_from_spec(spec);spec.loader.exec_module(mod)
        modes={label:dict(split=label!='legacy') for label in REQUIRED_MODES}
        binaries={label:Path(os.environ['SCRUBD_PARALLEL_AUTHORED_PROBE']) for label in modes}
        with tempfile.TemporaryDirectory() as p:
            summary=authored_smoke(modes,binaries,mod,Path(p))
            self.assertEqual(summary['modes'],8)
            self.assertGreater(summary['aggregate_rows'],600)
    def test_metadata_pair_golden_denominators(self):
        b=[('one',{'t:known':1,'t:literal_exact':0}),('two',{'t:known':1,'t:literal_exact':1})]
        c=[('one',{'t:known':1,'t:literal_exact':1}),('two',{'t:known':1,'t:literal_exact':1})]
        self.assertEqual(metadata_delta(b,c,'t:literal_exact','t:known')['paired_exact_rate_delta'],.5)
        with self.assertRaises(ValueError):metadata_delta(b,[('one',{}),c[1]],'t:literal_exact','t:known')
    def test_source_structures_are_independent_of_page_type(self):
        x={'page_type':'statistical-release','structure':{'tables':[]}}
        self.assertEqual(structures(x),[{'tables':[]}])
