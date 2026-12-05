import unittest
from evaluate_complete_threads import aggregate, metrics, paired_ci, private_probe
from unittest.mock import patch
import subprocess


def case(posts=None):
    doc={'type':'discussion','replies':posts,'forbidden':['editorial only']}
    docs=[] if posts is None else [doc]
    return {'discussion_scope':'complete-visible-capture','documents':docs}


def post(rid,text,parent=None,**attrs):
    return {'id':rid,'text':text,'parent_id':parent,**attrs}


def result(posts=None,text=''):
    return {'documents':[] if posts is None else [{'type':'discussion','text':text,'replies':posts}]}


class CompleteThreadsTest(unittest.TestCase):
    def test_negatives_not_false_missing(self):
        m=metrics(case(),result([],'reply form'))
        self.assertEqual(m['false_discussion_pages'],1)
        self.assertEqual(m['region_expected'],0)
        self.assertEqual(m['region_emitted'],1)
        self.assertEqual(aggregate([('d',m)])['region_type_count_precision'],0)
        self.assertIsNone(aggregate([('d',m)])['region_type_count_recall'])

    def test_extra_post_false_positive(self):
        target=case([post('a','first thread body',parent_known=True),
                     post('b','second reply payload','a',parent_known=True)])
        candidate=result([post('1','first thread body'),post('2','second reply payload','1'),post('3','extraneous unrelated text')])
        m=metrics(target,candidate); report=aggregate([('d',m)])
        self.assertEqual(m['identified_replies'],2)
        self.assertEqual(report['reply_precision'],2/3)
        self.assertEqual(report['reply_recall'],1)
        self.assertEqual(m['parent_exact'],2)
        self.assertEqual(m['completely_recovered_exact_bodies'],0)

    def test_unlabelled_metadata_is_not_negative(self):
        target=case([post('a','payload one',author_known=False,timestamp_known=False),
                     post('b','payload two',author_explicitly_absent=True)])
        got=result([post('1','payload one',author='unknown gold author'),post('2','payload two',author='invented')])
        m=metrics(target,got)
        self.assertEqual(m['author_known'],0)
        self.assertEqual(m['author_explicitly_absent'],1)
        self.assertEqual(m['author_false_attribution'],1)

    def test_order_and_invalid_topology(self):
        target=case([post('a','alpha body',parent_known=True),post('b','beta body','a',parent_known=True)])
        got=result([post('2','beta body','1'),post('1','alpha body')])
        m=metrics(target,got)
        self.assertEqual(m['order_inversions'],1)
        self.assertEqual(m['invalid_actual_topology'],1)
        self.assertEqual(m['parent_exact'],0)

    def test_rendered_markdown_and_independent_region_evidence(self):
        target=case([post('a','a substantive reply body',author_known=True,author='Expected')])
        target['documents'][0]['forbidden']=['editorial only']
        candidate=result([post('1','a substantive reply body',author='Wrong')],
                         'a substantive reply [body](url) and editorial [only](url)')
        m=metrics(target,candidate,'markdown')
        self.assertEqual(m['region_type_count_overlap'],1)
        self.assertEqual(m['region_evidence_matches'],1)
        self.assertEqual(m['discussion_raw_contamination'],0)
        self.assertEqual(m['discussion_visible_contamination'],1)
        self.assertEqual(m['exact_bodies'],1)
        self.assertEqual(m['author_incorrect_present'],1)
        # A role-labeled but unrelated output only counts as type count
        # overlap, not evidence-confirmed region correspondence.
        unrelated=metrics(target,result([],'unrelated reply form'),'plain')
        self.assertEqual(unrelated['region_type_count_overlap'],1)
        self.assertEqual(unrelated['region_evidence_matches'],0)

    def test_duplicate_actual_ids_cannot_earn_parent_credit(self):
        target=case([post('a','first body',parent_known=True),post('b','second text',parent_known=True)])
        got=result([post('1','first body'),post('1','second text')])
        m=metrics(target,got)
        self.assertEqual(m['identified_replies'],2)
        self.assertEqual(m['invalid_actual_threads'],1)
        self.assertEqual(m['parent_exact'],0)

    def test_multiple_complete_target_regions_rejected(self):
        target=case([post('1','first body')]); target['documents'].append({'type':'discussion','replies':[post('1','second body')]})
        with self.assertRaises(ValueError):metrics(target,result())

    def test_probe_failure_does_not_leak_private_path(self):
        with patch('evaluate_complete_threads.probe') as fn:
            fn.side_effect=subprocess.CalledProcessError(2,['binary','/private/source.html'])
            with self.assertRaisesRegex(RuntimeError,r'native private probe failed \(exit 2\)') as e:private_probe(['binary'],['/private/source.html'])
            self.assertNotIn('/private/source.html',str(e.exception))

    def test_partial_scope_rejected(self):
        with self.assertRaises(ValueError):metrics({'discussion_scope':'partial'},result())

    def test_domain_cluster_interval(self):
        b=[('d',metrics(case([post('1','foo')]),result()))]
        c=[('d',metrics(case([post('1','foo')]),result([post('1','foo')])))]
        self.assertEqual(paired_ci(b,c,draws=100)['ci95'],[1.0,1.0])
        self.assertEqual(paired_ci(b,c,draws=100)['cluster_domains'],1)


if __name__=='__main__': unittest.main()
