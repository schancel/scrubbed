#!/usr/bin/env python3
"""Compare Markdown structure with WCXB gold; aggregate counts only.
Requires markdown-it-py as an evaluation-only dependency.
"""
import argparse
from collections import Counter
import json
from pathlib import Path
from markdown_it import MarkdownIt
from compare_corpus import probe, words

PARSER=MarkdownIt("commonmark").enable("table")
TYPES={"heading_open":"heading","paragraph_open":"paragraph",
       "blockquote_open":"quote","list_item_open":"list_item",
       "table_open":"table","tr_open":"table_row",
       "fence":"code","code_block":"code"}

def features(text):
    counts=Counter()
    paragraphs=[]
    for t in PARSER.parse(text):
        if t.type in TYPES: counts[TYPES[t.type]]+=1
        if t.type=="inline":
            counts["image"]+=sum(c.type=="image" for c in (t.children or []))
            if t.content.strip(): paragraphs.append(words(t.content))
    return counts,paragraphs

def main():
    p=argparse.ArgumentParser()
    p.add_argument("manifest",type=Path)
    p.add_argument("wcxb_checkout",type=Path)
    p.add_argument("binary",type=Path)
    p.add_argument("--split",choices=["dev","heldout"],required=True)
    a=p.parse_args()
    root=a.manifest.resolve().parent
    cases=[c for c in json.loads(a.manifest.read_text()) if c["split"]==a.split and c.get("corpus")=="corpus-wcxb-v2"]
    expected=Counter(); recovered=Counter(); output=Counter(); paragraph_totals=Counter()
    tested=0
    sections=Counter()
    for start in range(0,len(cases),32):
        batch=cases[start:start+32]
        rows,_=probe([str(a.binary.resolve())],[root/c["path"] for c in batch])
        for c,row in zip(batch,rows):
            stem=Path(c["path"]).stem
            original_split,file_id=stem.split("-",1)
            ref=json.loads((a.wcxb_checkout/original_split/"ground-truth"/(file_id+".json")).read_text())["ground_truth"].get("main_content_markdown")
            if not isinstance(ref,str) or not ref.strip(): continue
            tested+=1
            g,gp=features(ref); o,op=features(row["text"])
            expected.update(g); output.update(o); recovered.update(g&o)
            # Text block overlap is an approximate retention measure, not
            # one-to-one DOM alignment. Count a gold block only once.
            cursor=0
            for idx,block in enumerate(gp):
                n=sum(block.values())
                if not n: continue
                paragraph_totals["reference"]+=1
                paragraph_totals["matched"]+=any(sum((block&other).values())/n>=0.9 for other in op)
                region=("begin","middle","end")[min(2,3*idx//max(1,len(gp)))]
                sections[region+"_reference"]+=1
                for j in range(cursor,len(op)):
                    if sum((block&op[j]).values())/n>=0.9:
                        paragraph_totals["ordered_matched"]+=1
                        sections[region+"_ordered_matched"]+=1
                        cursor=j+1
                        break
    print(json.dumps({"pages":tested,"reference":dict(expected),"output":dict(output),
                      "count_overlap":dict(recovered),"reference_blocks":paragraph_totals["reference"],
                      "matched_blocks":paragraph_totals["matched"],
                      "ordered_matched_blocks":paragraph_totals["ordered_matched"],
                      "sections":dict(sections)}))
if __name__=="__main__":main()
