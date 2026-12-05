#!/usr/bin/env python3
"""Compare local Scrubbed probes and pinned competitors over an offline manifest."""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
import re
import subprocess
import time

def words(text):
    # Character tokens for unsegmented Han/Japanese scripts, words elsewhere.
    return Counter(re.findall(r"[\u3400-\u9fff\u3040-\u30ff]|[^\W_\u3400-\u9fff\u3040-\u30ff]+",
                              text.casefold(), flags=re.UNICODE))

def score(gold, text):
    output = words(text)
    common = sum((gold & output).values())
    p = common / max(1, sum(output.values()))
    r = common / max(1, sum(gold.values()))
    return p, r, 2*p*r/(p+r) if p+r else 0

def probe(command, paths):
    start = time.monotonic()
    result = subprocess.run([*command, *map(str, paths)], check=True,
                            capture_output=True, text=True, timeout=180)
    rows = [json.loads(line) for line in result.stdout.rstrip("\n").split("\n")]
    if len(rows) != len(paths): raise ValueError("probe result count mismatch")
    return rows, time.monotonic() - start

def main():
    p = argparse.ArgumentParser()
    p.add_argument("manifest", type=Path)
    p.add_argument("--probe", action="append", nargs=2, metavar=("NAME","BINARY"), default=[])
    p.add_argument("--readability", type=Path)
    p.add_argument("--trafilatura", action="store_true")
    p.add_argument("--split", choices=["dev","heldout"], required=True)
    p.add_argument("--limit", type=int)
    p.add_argument("--by-domain", action="store_true", help="Include registrable-domain buckets (private report)")
    args = p.parse_args()
    root = args.manifest.resolve().parent
    cases = [c for c in json.loads(args.manifest.read_text()) if c["split"] == args.split]
    if args.limit: cases = cases[:args.limit]
    if not cases: p.error("selected split is empty")
    tools = [(name,[binary]) for name,binary in args.probe]
    if args.readability: tools.append(("readability",["node",str(args.readability)]))
    if args.trafilatura:
        import trafilatura
        import sys
        tools.append(("trafilatura",[sys.executable,str(Path(__file__).with_name("trafilatura_probe.py"))]))
    sums = defaultdict(lambda: [0,0.0,0.0,0.0,0,0.0,0,0,0,0,0,0])
    status = defaultdict(Counter)
    for start in range(0,len(cases),32):
        batch = cases[start:start+32]
        paths = [root/c["path"] for c in batch]
        gold = [words((root/c["gold"]).read_text()) for c in batch]
        for name, command in tools:
            rows, elapsed = probe(command, paths)
            for case, reference, row in zip(batch,gold,rows):
                quality = score(reference,row["text"])
                extracted = words(row["text"])
                overlap = sum((reference & extracted).values())
                size = (root / case["path"]).stat().st_size
                size_group = "<64KiB" if size < 65536 else "<1MiB" if size < 1048576 else ">=1MiB"
                buckets = ["all", "lang:"+str(case.get("language")), "style:"+str(case.get("style")),
                           "corpus:"+str(case.get("corpus",case.get("dataset"))),
                           "size:"+size_group]
                if args.by_domain:
                    buckets.append("domain:"+str(case.get("registrable_domain") or case.get("host") or "unknown"))
                for bucket in buckets:
                    r = sums[(name,bucket)]
                    r[0]+=1; r[1]+=quality[0]; r[2]+=quality[1]; r[3]+=quality[2]; r[4]+=bool(row["text"])
                    r[5]+=elapsed/len(batch)
                    r[6]+=overlap; r[7]+=sum(extracted.values()); r[8]+=sum(reference.values())
                    r[9]+=bool(row["text"]) and bool(reference) and overlap==0
                    r[10]+=bool(row["text"]) and bool(reference) and quality[0]<0.10
                    r[11]+=not bool(reference)
                status[name][row["status"]]+=1
    for (name,bucket), r in sorted(sums.items()):
        print(json.dumps({"tool":name,"group":bucket,"split":args.split,"pages":r[0],
                          "precision":r[1]/r[0],"recall":r[2]/r[0],"f1":r[3]/r[0],
                          "nonempty":r[4],"seconds":r[5],
                          "zero_overlap_nonempty":r[9],"low_precision_nonempty":r[10],
                          "empty_reference":r[11],"empty_output":r[0]-r[4],
                          "micro_precision":r[6]/max(1,r[7]),"micro_recall":r[6]/max(1,r[8]),
                          "micro_f1":2*r[6]/max(1,r[7]+r[8]),
                          **({"statuses":dict(status[name])} if bucket=="all" else {})}))
if __name__=="__main__":
    main()
