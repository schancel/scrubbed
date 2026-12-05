import unittest
import numpy as np
from classifier_block import labels, features, viterbi, constrained, transition_model, MAX_BLOCKS

def block(text,owner=0,hard=False):
    return {"text":text,"node":0,"owner":owner,"hard_chrome":hard,"features":[0.]*25}

class BlockExperimentTests(unittest.TestCase):
    def test_explicit_label_masking(self):
        record={"documents":[
            {"type":"article","required":["story"],"forbidden":["reply","chrome","partial","duplicate"]},
            {"type":"discussion","required":["reply"],"forbidden":["story","chrome","duplicate"]}]}
        y,total,matched=labels(record,[block(s) for s in ["story","reply","chrome","unknown","partial","duplicate","duplicate"]])
        np.testing.assert_array_equal(y,[0,1,3,-1,-1,-1,-1])
        self.assertEqual((total,matched),(2,2))

    def test_contradictory_labels_are_unknown(self):
        record={"documents":[{"type":"article","required":["same"],"forbidden":["same"]}]}
        y,total,matched=labels(record,[block("same")])
        np.testing.assert_array_equal(y,[-1])
        self.assertEqual((total,matched),(0,0))

    def test_context_respects_owner(self):
        x=features([block("a",1),block("b",2),block("c",2)],True)
        self.assertEqual(x[0,25],0)
        self.assertEqual(x[0,51],0)
        self.assertEqual(x[1,51],1)
        self.assertEqual(x[2,25],1)

    def test_boundary_and_hard_chrome(self):
        blocks=[block("a",1),block("b",2),block("nav",2,True)]
        scores=np.asarray([[.97,.01,.01,.01],[.01,.97,.01,.01],[.97,.01,.01,.01]])
        transitions=np.full((4,4),-100.)
        np.fill_diagonal(transitions,0.)
        out=viterbi(constrained(scores,blocks),blocks,transitions)
        np.testing.assert_array_equal(out,[0,1,3])

    def test_transition_skips_unknowns_and_boundary(self):
        blocks=[block("a",1),block("b",1),block("c",1),block("d",2)]
        trans=transition_model([(blocks,np.array([0,-1,1,0]),0,0)])
        np.testing.assert_allclose(np.exp(trans),.25)

    def test_block_bound(self):
        with self.assertRaises(ValueError):
            viterbi(np.zeros((MAX_BLOCKS+1,4)),[block("a")]* (MAX_BLOCKS+1),np.zeros((4,4)))

if __name__=="__main__":unittest.main()
