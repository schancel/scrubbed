#!/usr/bin/env python3
"""Compare actual rendered Markdown against independently annotated visible DOM structure.

Only aggregate results are printed. GFM has no merged-cell model: the grid
metric concerns explicit source-cell anchors and dimensions, NOT whether
Markdown can recover each original rowspan/colspan attribute. No table count
overlap can establish table correspondence.
"""
import argparse
import collections
import hashlib
import json
import pathlib
import random
import re
import subprocess
import unicodedata
from urllib.parse import unquote

from markdown_it import MarkdownIt

PARSER = MarkdownIt("commonmark").enable("table")
FEATURES = ("headings", "list_items", "quotes", "images", "captions", "paragraphs")


def norm(text):
    return " ".join(unicodedata.normalize("NFC", text).split())


def visible_inline(token):
    spans = []
    for child in token.children or ():
        if child.type in ("text", "text_special", "code_inline"):
            spans.append(child.content)
        elif child.type == "image":
            spans.append(visible_inline(child) if child.children else child.content)
        elif child.type in ("softbreak", "hardbreak"):
            spans.append(" ")
    return norm("".join(spans))


def markdown_structure(text):
    result = {key: [] for key in FEATURES}
    result["tables"] = []
    result["paragraphs"] = []
    open_blocks = []
    table = None
    row = None
    table_cell = None
    for token in PARSER.parse(text):
        kind = token.type
        if kind == "table_open":
            table = {"rows": [], "header": False}
        elif kind == "thead_open":
            if table is not None:
                table["header"] = True
        elif kind == "tr_open":
            row = []
        elif kind in ("th_open", "td_open"):
            table_cell = []
        elif kind in ("th_close", "td_close"):
            row.append(norm(" ".join(table_cell)))
            table_cell = None
        elif kind == "tr_close":
            table["rows"].append(row)
            row = None
        elif kind == "table_close":
            result["tables"].append(table)
            table = None
        elif kind in ("heading_open", "list_item_open", "blockquote_open", "paragraph_open"):
            feature = {"heading_open": "headings", "list_item_open": "list_items",
                       "blockquote_open": "quotes", "paragraph_open": "paragraphs"}[kind]
            # Reserve output index now so outer nested nodes retain source order.
            result[feature].append(None)
            open_blocks.append((feature, len(result[feature])-1,
                                int(token.tag[1:]) if feature == "headings" else None, []))
        elif kind in ("heading_close", "list_item_close", "blockquote_close", "paragraph_close"):
            feature, index, level, parts = open_blocks.pop()
            value = norm(" ".join(parts))
            result[feature][index] = (level, value) if level else value
        elif kind == "inline":
            value = visible_inline(token)
            if table_cell is not None:
                table_cell.append(value)
            for _, _, _, parts in open_blocks:
                if value:
                    parts.append(value)
            for child in token.children or ():
                if child.type == "image":
                    result["images"].append(unquote(child.attrGet("src") or ""))
    return result


def source_table(table):
    anchors = {}
    width = 0
    header = False
    for row in table["rows"]:
        for cell in row:
            r, c = cell["row"], cell["column"]
            if r < 0 or c < 0 or (r,c) in anchors:
                raise ValueError("invalid source table anchors")
            anchors[r,c] = norm(cell["text"])
            width = max(width, c + max(1, cell.get("colspan", 1)))
            header |= r == 0 and cell.get("header", False)
    return {"cells": {k:v for k,v in anchors.items() if v},
            "shape": (len(table["rows"]), width), "header":header}


def rendered_table(table, expected_header=None):
    rows = table["rows"]
    # GFM requires a header; the option inserts an all-empty one only where
    # the source's first row contains no header. Preserve real first rows.
    if expected_header is False and table["header"] and rows and not any(rows[0]):
        rows = rows[1:]
    return {"cells": {(r,c):norm(value) for r,row in enumerate(rows)
                      for c,value in enumerate(row) if norm(value)},
            "shape": (len(rows), max((len(row) for row in rows), default=0))}


def correspondence(g, o):
    return sum((collections.Counter(g["cells"].values()) &
                collections.Counter(o["cells"].values())).values())


def correspondence_weight(g, o):
    # A single coincidentally shared label in a large table is insufficient.
    # This conservative, predeclared content-correspondence threshold avoids
    # giving partial unrelated grids a structural match by count alone.
    overlap = correspondence(g, o)
    return overlap if overlap and 2*overlap >= max(len(g["cells"]),len(o["cells"])) else 0


def ordered_pairs(left, right, weight):
    """Max-weight noncrossing pairing; unmatched items receive no credit."""
    if len(left) * len(right) > 1_000_000:
        # Refuse ambiguous evaluation work, not an invented result.
        raise ValueError("structural alignment exceeds evaluation bound")
    previous = [0] * (len(right)+1)
    choices = []
    for value in left:
        current = [0]
        row = bytearray()
        for j, other in enumerate(right):
            w = weight(value, other)
            pair = previous[j] + w if w > 0 else -1
            if pair > max(previous[j+1], current[j]):
                current.append(pair); row.append(3)
            elif previous[j+1] >= current[j]:
                current.append(previous[j+1]); row.append(1)
            else:
                current.append(current[j]); row.append(2)
        choices.append(row)
        previous = current
    result = []
    i,j = len(left),len(right)
    while i and j:
        step = choices[i-1][j-1]
        if step == 3:
            result.append((i-1,j-1)); i -= 1; j -= 1
        elif step == 1:
            i -= 1
        else:
            j -= 1
    return result[::-1]


def metrics(structures, markdown):
    out = markdown_structure(markdown)
    gold = {f: [] for f in FEATURES}
    gold_tables = []
    for doc in structures:
        gold_tables += [source_table(t) for t in doc.get("tables", [])]
        for f in FEATURES:
            for value in doc.get(f, []):
                if f == "headings":
                    gold[f].append((value["level"],norm(value["text"])))
                elif f == "images":
                    gold[f].append(unquote(value["src"]))
                else:
                    gold[f].append(norm(value["text"]))
    result = collections.Counter()
    output_tables = out["tables"]
    pairs = ordered_pairs(gold_tables, output_tables,
        lambda g,o: correspondence_weight(g, rendered_table(o, g["header"])))
    result["table_reference"] = len(gold_tables)
    result["table_output"] = len(output_tables)
    result["table_corresponding"] = len(pairs)
    result["cell_reference"] = sum(len(t["cells"]) for t in gold_tables)
    result["cell_output"] = sum(len(rendered_table(t)["cells"]) for t in output_tables)
    for gi,oi in pairs:
        g=gold_tables[gi]
        o=rendered_table(output_tables[oi],g["header"])
        result["cell_corresponding"] += correspondence(g,o)
        result["cell_anchor_exact"] += sum(o["cells"].get(k) == v for k,v in g["cells"].items())
        result["table_shape_exact"] += g["shape"] == o["shape"]
        result["table_grid_exact"] += g["shape"] == o["shape"] and g["cells"] == o["cells"]
    for f in FEATURES:
        if not any(f in doc for doc in structures):
            continue
        # Captions have no intrinsic GFM caption node. Test ordered literal
        # paragraph correspondence without claiming caption semantics.
        values = out["paragraphs"] if f == "captions" else out[f]
        expected = gold[f]
        result[f+"_reference"] = len(expected)
        if f != "captions":
            result[f+"_output"] = len(values)
        result[f+"_exact"] = len(ordered_pairs(expected, values, lambda a,b: int(a == b and bool(a))))
    return result


def private_probe(command, paths):
    try:
        result = subprocess.run([*command, *map(str,paths)], capture_output=True,
                                check=True, timeout=300)
        rows = [json.loads(line) for line in result.stdout.splitlines()]
        if len(rows) != len(paths):
            raise ValueError("native output row count differs")
        return rows
    except (subprocess.CalledProcessError,subprocess.TimeoutExpired,ValueError,OSError):
        raise RuntimeError("private native evaluation failed; diagnostics withheld") from None


def historical_wcxb(cases, checkout):
    """Use the dataset's supplied Markdown projection, not inferred DOM spans.

    This tracks loss/regressions on existing labelled Markdown; the supplied
    gold cannot certify original HTML span positions.
    """
    for c in cases:
        if c.get("corpus") != "corpus-wcxb-v2":
            continue
        upstream_split, file_id = pathlib.Path(c["path"]).stem.split("-", 1)
        ref = checkout / upstream_split / "ground-truth" / (file_id+".json")
        markdown = json.loads(ref.read_bytes())["ground_truth"].get("main_content_markdown")
        if not isinstance(markdown,str) or not markdown.strip():
            continue
        parsed = markdown_structure(markdown)
        structure = {
            "tables":[{"rows":[
                [{"row":r,"column":j,"text":text,"colspan":1,"rowspan":1,
                  "header":r==0 and table["header"]}
                 for j,text in enumerate(row)]
                for r,row in enumerate(table["rows"])]}
                for table in parsed["tables"]],
            "headings":[{"level":level,"text":text} for level,text in parsed["headings"]],
            "images":[{"src":src} for src in parsed["images"]],
            "quotes":[{"text":t} for t in parsed["quotes"]],
            "list_items":[{"text":t} for t in parsed["list_items"]],
            "paragraphs":[{"text":t} for t in parsed["paragraphs"]]
        }
        # Avoid claiming a gold caption semantics not annotated by WCXB.
        yield {**c,"documents":[{"type":"article","structure":structure}]}


def run(manifest, partition, commands, wcxb=None, expected_sha=None):
    base = manifest.resolve().parent
    raw = manifest.read_bytes()
    digest = hashlib.sha256(raw).hexdigest()
    if expected_sha is not None and digest != expected_sha:
        raise ValueError("private manifest differs from its sealed identity")
    cases = [c for c in json.loads(raw) if c["partition"] == partition]
    if wcxb is not None:
        cases=list(historical_wcxb(cases,wcxb))
    def structures(c):
        # Standalone editorial manifest or independently owned mixed-doc gold.
        if c.get("structure") is not None and c.get("source_xpaths"):
            return [c["structure"]]
        if c.get("structure_gold") is not None and c.get("page_type") == "article":
            # Multilingual annotations are explicit source-node roles. Missing
            # text or unsupported heading level stays unknown, not empty gold.
            structure = collections.defaultdict(list)
            role_keys = {"paragraph":"paragraphs", "list_item":"list_items",
                         "quote":"quotes", "caption":"captions"}
            for node in c["structure_gold"]:
                role=node["role"]
                if role=="image" and node.get("src"):
                    structure["images"].append({"src":node["src"]})
                elif role=="heading" and node.get("text"):
                    m=re.fullmatch(r"h([1-6])(?:\[\d+\])?",node["xpath"].rsplit("/",1)[-1])
                    if m:
                        structure["headings"].append({"text":node["text"],"level":int(m.group(1))})
                elif role in role_keys and node.get("text"):
                    structure[role_keys[role]].append({"text":node["text"]})
            return [dict(structure)] if structure else []
        return [d["structure"] for d in c.get("documents",[])
                if d["type"]=="article" and d.get("structure") is not None]
    cases=[c for c in cases if structures(c)]
    if not cases:
        raise ValueError("no eligible labelled editorial structures")
    aggregate = {name:collections.Counter() for name in commands}
    domain = collections.defaultdict(lambda: {name:collections.Counter() for name in commands})
    strata = collections.defaultdict(lambda: {name:collections.Counter() for name in commands})
    families = set()
    for start in range(0,len(cases),32):
        batch = cases[start:start+32]
        paths = [base / c["path"] for c in batch]
        for p,c in zip(paths,batch):
            if hashlib.sha256(p.read_bytes()).hexdigest() != c["sha256"]:
                raise ValueError("private HTML changed since annotation")
        for name,command in commands.items():
            # Rehash source bytes immediately before each native batch.
            if any(hashlib.sha256(p.read_bytes()).hexdigest() != c["sha256"]
                   for p,c in zip(paths,batch)):
                raise ValueError("private HTML changed during evaluation")
            rows = private_probe(command,paths)
            for c, output in zip(batch,rows):
                s = structures(c)
                m = metrics(s,output["text"])
                m["pages"] = 1
                m["nonempty"] = bool(output["text"])
                aggregate[name].update(m)
                domain[c["registrable_domain"]][name].update(m)
                families.add(c.get("publisher_family") or c["registrable_domain"])
                size=(base/c["path"]).stat().st_size
                for stratum in ("language:"+str(c.get("language") or "unknown"),
                                "type:"+str(c.get("page_type") or "unknown"),
                                "size:"+("<64KiB" if size<65536 else
                                         "<1MiB" if size<1048576 else ">=1MiB")):
                    strata[stratum][name].update(m)
    return aggregate,domain,strata,len(families),digest


# Each rate denominator is explicit. Caption labels can only establish
# literal-paragraph recall, not semantic-caption precision in GFM.
RATE_FIELDS = {
    "cell_anchor_f1":("cell_anchor_exact","cell_reference","cell_output"),
    "table_correspondence_f1":("table_corresponding","table_reference","table_output"),
    "table_grid_f1":("table_grid_exact","table_reference","table_output"),
    **{feature+"_f1":(feature+"_exact",feature+"_reference",feature+"_output")
       for feature in FEATURES if feature != "captions"},
    "caption_literal_recall":("captions_exact","captions_reference",None),
}


def score_fields(count, fields):
    match, ref, out = fields
    denom=count[ref]+count[out] if out else count[ref]
    return (2 if out else 1)*count[match]/denom if denom else None


def f1(count):
    return score_fields(count,RATE_FIELDS["cell_anchor_f1"]) or 0.0


def paired_intervals(domain,baseline,candidate):
    if not domain:
        return {}
    groups=list(domain.values())
    aa,bb=collections.Counter(),collections.Counter()
    for g in groups:
        aa.update(g[baseline]);bb.update(g[candidate])
    active={k:v for k,v in RATE_FIELDS.items()
            if score_fields(aa,v) is not None and score_fields(bb,v) is not None}
    if all(g[baseline]==g[candidate] for g in groups):
        return {k:[0.0,0.0] for k in active}
    rng=random.Random(983)
    samples={k:[] for k in active}
    for _ in range(2000):
        a,b=collections.Counter(),collections.Counter()
        for g in rng.choices(groups,k=len(groups)):
            a.update(g[baseline]);b.update(g[candidate])
        for k,fields in active.items():
            x,y=score_fields(a,fields),score_fields(b,fields)
            if x is not None and y is not None:
                samples[k].append(100*(y-x))
    result={}
    for key,values in samples.items():
        if values:
            values.sort()
            result[key]=[values[int(.025*(len(values)-1))],
                         values[int(.975*(len(values)-1))]]
    return result


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("manifest",type=pathlib.Path)
    ap.add_argument("--partition",choices=("dev","validation"),required=True)
    ap.add_argument("--expected-manifest-sha256")
    ap.add_argument("--whole",action="store_true",help="Whole-tree renderer diagnostic; includes chrome")
    ap.add_argument("--wcxb-checkout",type=pathlib.Path,help="Historical supplied Markdown projection; not DOM span truth")
    ap.add_argument("--mode",nargs=3,action="append",metavar=("NAME","BINARY","OPTIONS"),required=True)
    args=ap.parse_args()
    commands={name:[str(pathlib.Path(binary).resolve()),*(["--whole"] if args.whole else []),"--options",options]
              for name,binary,options in args.mode}
    aggregate,domain,strata,families,digest=run(args.manifest,args.partition,commands,args.wcxb_checkout,args.expected_manifest_sha256)
    report={"partition":args.partition,"domain_count":len(domain),"family_count":families,
            "manifest_sha256":digest,"mode":{},"strata":strata,
            "scope":"whole-tree diagnostic" if args.whole else "selected editorial stage",
            "gold_basis":"supplied-wcxb-markdown-projection" if args.wcxb_checkout else "independent-visible-dom-anchors"}
    baseline=next(iter(commands))
    for mode,counts in aggregate.items():
        intervals=paired_intervals(domain,baseline,mode)
        report["mode"][mode]={**counts,
            **{k:score_fields(counts,v) for k,v in RATE_FIELDS.items()},
            "paired_domain_cluster_delta_pp_95":intervals.get("cell_anchor_f1",[]),
            "paired_domain_cluster_rate_deltas_pp_95":intervals}
    print(json.dumps(report,sort_keys=True))

if __name__=="__main__":main()
