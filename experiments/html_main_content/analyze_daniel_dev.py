#!/usr/bin/env python3
"""Development-only aggregate diagnostics for DAnIEL Chinese; no text output.

Uses identical native/Readability score metrics to compare_corpus.py and
an independent lxml whole-node token-overlap proxy (not native alignment).
The manifest must consist exclusively of development rows.
"""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
from statistics import mean, median

from lxml import html
from compare_corpus import probe, score, words


def structural(path, gold):
    tree = html.fromstring(path.read_text(encoding="utf-8"))
    for element in tree.xpath("//script|//style|//noscript|//head|//template"):
        element.drop_tree()
    body = words(" ".join(tree.itertext()))
    visible = sum((body & gold).values()) / max(sum(gold.values()), 1)

    def tagname(node):
        return node.tag.lower() if isinstance(node.tag, str) else ""

    types = Counter(tagname(node) for node in tree.iter())
    best = (0, "", 0, 0)
    # A reference-guided whole-node oracle, not an extraction rule or a
    # production metric. Counts are approximate, especially in Han text.
    for node in tree.iter():
        tag = tagname(node)
        if tag not in {"article", "main", "section", "div", "td", "p",
                       "tbody", "table", "ul", "body"}:
            continue
        precision, recall, f1 = score(gold, " ".join(node.itertext()))
        if f1 > best[0]:
            best = (f1, tag, precision, recall)
    return {"best": best, "visible": visible,
            "hasArticle": bool(types["article"] or types["main"]),
            "tableHeavy": types["td"] >= 10, "pCount": types["p"],
            "goldTokens": sum(gold.values())}


def summarize(items):
    return {
        "pages": len(items),
        "status": Counter(x["status"] for x in items),
        "parse_failure_reasons": Counter(x["diag"].get("failure", "none") for x in items
                                         if x["status"] == "parse_failed"),
        "decode_failure_reasons": Counter(x["diag"].get("decodeReason", "none") for x in items
                                          if x["status"] == "parse_failed"),
        "native_selected_tag": Counter(x["diag"].get("selectedTag", "none") for x in items),
        "lxml_best_subtree_tag": Counter(x["structure"]["best"][1] for x in items),
        "lxml_best_f1_ge_80_tag": Counter(x["structure"]["best"][1] for x in items
                                        if x["structure"]["best"][0] >= .8),
        "table_heavy": sum(x["structure"]["tableHeavy"] for x in items),
        "has_article_or_main": sum(x["structure"]["hasArticle"] for x in items),
        "p_count_median": median(x["structure"]["pCount"] for x in items),
        "reference_token_median": median(x["structure"]["goldTokens"] for x in items),
        "reference_visible_proxy_mean": mean(x["structure"]["visible"] for x in items),
        "best_subtree_f1_proxy_mean": mean(x["structure"]["best"][0] for x in items),
        "current_macro_prf": [mean(x["s"][i] for x in items) for i in range(3)],
        "mozilla_macro_prf": [mean(x["m"][i] for x in items) for i in range(3)],
    }


def analyze(manifest, initial, current, diagnostic, readability):
    rows = json.loads(manifest.read_text(encoding="utf-8"))
    if not rows or any(row.get("split") != "dev" or row.get("dataset") != "DAnIEL-v2.1"
                       for row in rows):
        raise ValueError("must be a DAnIEL development-only manifest")
    root = manifest.resolve().parent
    groups = defaultdict(list)
    changed = 0
    for i in range(0, len(rows), 32):
        batch = rows[i:i+32]
        paths = [root / row["path"] for row in batch]
        old, _ = probe([str(initial)], paths)
        new, _ = probe([str(current)], paths)
        diagnostics, _ = probe([str(diagnostic)], paths)
        mozilla, _ = probe(["node", str(readability)], paths)
        for case, before, after, diag, comparator in zip(batch, old, new, diagnostics, mozilla):
            gold = words((root / case["gold"]).read_text(encoding="utf-8"))
            sp, sr, sf = score(gold, after["text"])
            mp, mr, mf = score(gold, comparator["text"])
            changed += before != after
            structure = structural(root / case["path"], gold)
            record = {"status": after["status"], "s": (sp, sr, sf), "m": (mp, mr, mf),
                      "diag": diag, "structure": structure}
            groups["all"].append(record)
            if sf < .8:
                groups["current_F1_below_80"].append(record)
            if mf - sf > .2:
                groups["mozilla_lead_gt_20pp"].append(record)
            if sf - mf > .2:
                groups["current_lead_gt_20pp"].append(record)
            if not after["text"]:
                groups["empty_current"].append(record)
            elif sp < .1:
                groups["low_precision_under_10pct"].append(record)
            elif sp >= .8 and sr < .8:
                groups["high_precision_low_recall"].append(record)
            elif sr >= .8 and sp < .8:
                groups["high_recall_low_precision"].append(record)
            if structure["visible"] < .8:
                groups["reference_not_visible_proxy"].append(record)
    report = {key: summarize(values) for key, values in groups.items()}
    report["exact_initial_current_changed_pages"] = changed
    top = Counter()
    for item in groups.get("empty_current", []):
        candidates = item["diag"].get("candidates") or []
        if candidates:
            candidate = candidates[0]
            score_bin = "lt150" if candidate["score"] < 150 else "ge150"
            size_bin = "lt200" if candidate["bytes"] < 200 else "ge200"
            top[f"{candidate['tag']}:score_{score_bin}:bytes_{size_bin}"] += 1
    report["abstention_top_candidate_bins"] = top
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    for name in ("initial", "current", "diagnostic", "readability"):
        parser.add_argument("--" + name, required=True, type=Path)
    args = parser.parse_args()
    print(json.dumps(analyze(args.manifest, args.initial.resolve(), args.current.resolve(),
                             args.diagnostic.resolve(), args.readability.resolve()), indent=2))


if __name__ == "__main__":
    main()
