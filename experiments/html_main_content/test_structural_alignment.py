import unittest
from evaluate_structural_alignment import metrics, markdown_structure, ordered_pairs

def label(rows):
    return {"tables":[{"rows": [[{"row":r,"column":c,"text":v,"rowspan":1,
                "colspan":1,"header":r==0} for c,v in enumerate(row)] for r,row in enumerate(rows)]}]}

class StructuralAlignment(unittest.TestCase):
    def test_grid_anchor_not_counts(self):
        s = label([["Name","Hours"],["Harbor","9"]])
        a=metrics([s],"| Name | Hours |\n|---|---|\n| Harbor | 9 |")
        b=metrics([s],"| Hours | Name |\n|---|---|\n| 9 | Harbor |")
        self.assertEqual(a["table_grid_exact"],1)
        self.assertEqual(a["cell_anchor_exact"],4)
        self.assertEqual(b["table_corresponding"],1)
        self.assertEqual(b["cell_anchor_exact"],0)
        self.assertEqual(b["table_grid_exact"],0)

    def test_span_and_headerless(self):
        s={"tables":[{"rows":[
            [{"row":0,"column":0,"text":"Office","rowspan":2,"colspan":1,"header":False},
            {"row":0,"column":1,"text":"9","rowspan":1,"colspan":1,"header":False}],
            [{"row":1,"column":1,"text":"8","rowspan":1,"colspan":1,"header":False}]]}]}
        good=metrics([s],"| | |\n|---|---|\n| Office | 9 |\n|  | 8 |")
        bad=metrics([s],"| | |\n|---|---|\n| Office | 9 |\n| 8 | |")
        self.assertEqual(good["table_grid_exact"],1)
        self.assertEqual(good["cell_anchor_exact"],3)
        self.assertEqual(bad["cell_anchor_exact"],2)

    def test_no_correlation_for_coincidental_label(self):
        s=label([["Name","Hours"],["Harbor","9"]])
        a=metrics([s],"| Wrong | Hours |\n|---|---|\n| Hill | 5 |")
        self.assertEqual(a["table_output"],1)
        self.assertEqual(a["table_corresponding"],0)
        self.assertEqual(a["cell_anchor_exact"],0)

    def test_markup_not_visible(self):
        s=label([["H"],["word"]])
        a=metrics([s],"| H |\n|---|\n| [wrong](https://test.invalid/word) |")
        self.assertEqual(a["cell_anchor_exact"],1)
        self.assertEqual(markdown_structure("**bold** [label](</url>)")["paragraphs"],["bold label"])

    def test_nested_order_and_caption(self):
        s={"headings":[{"level":2,"text":"Heading"}],"list_items":[{"text":"Parent Child"},{"text":"Child"}],
           "quotes":[{"text":"Quotation"}],"images":[{"src":"/example.jpg"}],"captions":[{"text":"Image caption"}]}
        md="## Heading\n\n- Parent\n  - Child\n\n> Quotation\n\n![Image](</example.jpg>)\n\nImage caption\n"
        out=metrics([s],md)
        for f,n in [("headings",1),("list_items",2),("quotes",1),("images",1),("captions",1)]:
            self.assertEqual(out[f+"_exact"],n)

    def test_one_to_one_order(self):
        self.assertEqual(len(ordered_pairs(["x","x"],["x"],lambda a,b:int(a==b))),1)
        self.assertEqual(len(ordered_pairs(["x","y"],["y","x"],lambda a,b:int(a==b))),1)

if __name__=="__main__":unittest.main()
