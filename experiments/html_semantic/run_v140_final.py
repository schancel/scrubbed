#!/usr/bin/env python3
"""Evaluate frozen v1.4.0 candidate vs released v1.3.0 on fresh v1.4.0 dev/validation/one-shot final."""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
import tempfile
from collections import Counter
from pathlib import Path

from v140_corpus_custody import admit_v140_final_once, load_v140_seals, verify_v140_partition

TOKEN_RE = re.compile(r"\w+", re.UNICODE)


def tokenize(text: str) -> Counter:
    return Counter(TOKEN_RE.findall(text.lower()))


def prf1(pred_text: str, gold_text: str) -> tuple[float, float, float, int, int, int]:
    p = tokenize(pred_text)
    g = tokenize(gold_text)
    overlap = sum((p & g).values())
    np = sum(p.values())
    ng = sum(g.values())
    prec = overlap / np if np else (1.0 if not ng else 0.0)
    rec = overlap / ng if ng else 1.0
    f1 = (2 * prec * rec / (prec + rec)) if (prec + rec) else 0.0
    return prec, rec, f1, overlap, np, ng


def sha256file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def run_default_markdown(binary: Path, html_by_id: dict[str, str]) -> dict[str, str | None]:
    with tempfile.TemporaryDirectory() as td:
        in_lines = [json.dumps({"id": k, "html": v}) for k, v in html_by_id.items()]
        cmd = [
            str(binary), "run", "--input", "-", "--output", "-",
            "--jsonl-fields", "html",
            "--max-jsonl-line-bytes", "8388608",
            "--max-jsonl-output-bytes", "4194304",
            "--stage", "extract=html-main-content-markdown",
        ]
        res = subprocess.run(cmd, input="\n".join(in_lines) + "\n", capture_output=True, text=True)
        out = {k: None for k in html_by_id}
        for line in res.stdout.splitlines():
            if not line.strip():
                continue
            obj = json.loads(line)
            out[obj["id"]] = obj.get("html")
        return out


V130_OPT_FLAGS = [
    "annotate-source-metadata",
    "include-source-identity",
    "reconcile-source-evidence",
    "reconcile-owned-metadata",
    "owned-editorial",
    "include-region-evidence",
    "include-alternates",
    "include-discussion-graph",
    "generalize-alternates",
    "generalize-structured-alternates",
    "generalize-discussion",
    "generalize-ui-controls",
    "generalize-conventional-discussion",
    "corroborate-alternate-markup",
    "recover-fragmented-editorial",
    "recover-unclassified-editorial",
    "include-document-support",
    "repair-source-table-headers",
    "include-scoped-header-row-support",
    "recover-equivalent-editorial-ties",
    "recover-complete-native-list",
    "recover-source-lazy-images",
]

V140_EXTRA_FLAGS = [
    "carry-unassigned-discussion-context",
    "recover-nested-article-cards",
    "recover-liveblog-updates",
]


def run_split_fanout(binary: Path, html_by_id: dict[str, str], flags: list[str]) -> tuple[dict[str, list[dict]], dict]:
    with tempfile.TemporaryDirectory() as td:
        side = Path(td) / "sidecar.jsonl"
        in_lines = [json.dumps({"id": k, "html": v}) for k, v in html_by_id.items()]
        cmd = [
            str(binary), "run", "--input", "-", "--output", "-",
            "--sidecar-output", str(side),
            "--jsonl-fields", "html",
            "--jsonl-split-fanout",
            "--max-jsonl-children-per-record", "64",
            "--dataset-namespace", "v140eval", "--source-key", "eval",
            "--max-jsonl-line-bytes", "8388608",
            "--max-jsonl-output-bytes", "4194304",
            "--max-jsonl-sidecar-bytes", "134217728",
            "--stage", "own=html-ownership-split",
        ]
        for fl in flags:
            cmd.extend(["--stage-option", f"{fl}=boolean:true"])
        cmd.extend(["--stage", "publish=document-metadata-publish"])
        res = subprocess.run(cmd, input="\n".join(in_lines) + "\n", capture_output=True, text=True)
        out_lines = [json.loads(l) for l in res.stdout.splitlines() if l.strip()]
        side_lines = [json.loads(l) for l in side.read_text(encoding="utf-8").splitlines() if l.strip()] if side.exists() else []
        assert len(out_lines) == len(side_lines), f"stdout/sidecar mismatch: {len(out_lines)} vs {len(side_lines)}"
        by_id: dict[str, list[dict]] = {k: [] for k in html_by_id}
        wire_checks = {"children": len(out_lines), "identity_exact": 0, "alt_version_string": 0, "alt_version_nonstring": 0}
        for o, s in zip(out_lines, side_lines):
            if (o["documentId"] == s["documentId"] and o["parentId"] == s["parentId"]
                    and o["childOrdinal"] == s["childOrdinal"]):
                wire_checks["identity_exact"] += 1
            secs = {}
            for sec in s.get("structuredSections", []):
                secs[sec["sectionId"]] = json.loads(bytes.fromhex(sec["payload"]).decode("utf-8"))
            if "alternate-representations:v1" in secs:
                v = secs["alternate-representations:v1"].get("version")
                if v == "alternate-representations:v1":
                    wire_checks["alt_version_string"] += 1
                else:
                    wire_checks["alt_version_nonstring"] += 1
            fields = {f["name"]: f["value"] for f in s.get("fields", [])}
            by_id[o["id"]].append({
                "childOrdinal": o["childOrdinal"],
                "content": o.get("html") or "",
                "sections": secs,
                "fields": fields,
            })
        return by_id, wire_checks


def evaluate_partition(
    partition: str,
    config_path: Path,
    v130_bin: Path,
    v140_bin: Path,
) -> dict:
    cohorts = verify_v140_partition(config_path, partition)
    cohort_results = {}

    for cname, cohort in sorted(cohorts.items()):
        root = cohort["root"]
        cases = cohort["cases"]
        html_by_id = {}
        gold_by_id = {}
        meta_by_id = {}
        for idx, c in enumerate(cases):
            cid = f"case-{idx:03d}"
            html_by_id[cid] = (root / c["path"]).read_text(encoding="utf-8", errors="replace")
            if cohort["kind"] == "mixed":
                gold_texts = [(root / d["gold"]).read_text(encoding="utf-8", errors="replace") for d in c.get("documents", [])]
                gold_by_id[cid] = "\n\n".join(gold_texts)
            else:
                gold_by_id[cid] = (root / c["gold"]).read_text(encoding="utf-8", errors="replace")
            meta_by_id[cid] = {
                "language": c.get("language"),
                "page_type": c.get("page_type"),
                "has_main_article_h1": bool(c.get("has_main_article_h1")),
                "post_count": len(c.get("documents", [])) if cohort["kind"] == "mixed" else 0,
            }

        def_v130 = run_default_markdown(v130_bin, html_by_id)
        def_v140 = run_default_markdown(v140_bin, html_by_id)
        default_exact = sum(1 for k in html_by_id if def_v130[k] == def_v140[k])

        def score_default(outputs: dict[str, str | None]) -> dict:
            ps, rs, fs = [], [], []
            tot_o = tot_p = tot_g = 0
            nonempty = 0
            for k, g in gold_by_id.items():
                pred = outputs.get(k) or ""
                if pred.strip():
                    nonempty += 1
                p, r, f, ov, np_, ng_ = prf1(pred, g)
                ps.append(p); rs.append(r); fs.append(f)
                tot_o += ov; tot_p += np_; tot_g += ng_
            micro_p = tot_o / tot_p if tot_p else 0.0
            micro_r = tot_o / tot_g if tot_g else 0.0
            micro_f1 = (2 * micro_p * micro_r / (micro_p + micro_r)) if (micro_p + micro_r) else 0.0
            return {
                "pages": len(gold_by_id),
                "nonempty": nonempty,
                "macro_precision": round(sum(ps) / len(ps), 6) if ps else 0.0,
                "macro_recall": round(sum(rs) / len(rs), 6) if rs else 0.0,
                "macro_f1": round(sum(fs) / len(fs), 6) if fs else 0.0,
                "micro_f1": round(micro_f1, 6),
            }

        split_v130opts, wire130 = run_split_fanout(v140_bin, html_by_id, V130_OPT_FLAGS)
        split_v140opts, wire140 = run_split_fanout(v140_bin, html_by_id, V130_OPT_FLAGS + V140_EXTRA_FLAGS)

        def score_split(by_id: dict[str, list[dict]], wire: dict) -> dict:
            ps, rs, fs = [], [], []
            tot_o = tot_p = tot_g = 0
            kinds = Counter()
            pub_present = 0
            lang_present = 0
            liveblog_pages = 0
            liveblog_updates_total = 0
            nested_card_pages = 0
            nested_cards_total = 0
            unassigned_ctx_pages = 0
            forum_vertices_total = 0
            no_source_map = 0
            for k, g in gold_by_id.items():
                children = by_id.get(k, [])
                if not children:
                    kinds["quarantined"] += 1
                    pred = ""
                else:
                    primary = children[0]
                    sem = primary["sections"].get("semantic-document:v1", {})
                    kind = sem.get("kind", "missing")
                    kinds[kind] += 1
                    reg = primary["sections"].get("ownership-region:v1", {})
                    if reg.get("status") == "no-source-map":
                        no_source_map += 1
                    if primary["fields"].get("publisher-name"):
                        pub_present += 1
                    if primary["fields"].get("declared-language"):
                        lang_present += 1
                    if "liveblog-updates:v1" in primary["sections"]:
                        lb = primary["sections"]["liveblog-updates:v1"]
                        liveblog_pages += 1
                        liveblog_updates_total += len(lb.get("updates", []))
                    if "nested-article-cards:v1" in primary["sections"]:
                        nc = primary["sections"]["nested-article-cards:v1"]
                        nested_card_pages += 1
                        nested_cards_total += len(nc.get("cards", []))
                    for ch in children:
                        dg = ch["sections"].get("discussion-graph:v1", {})
                        if "vertices" in dg:
                            forum_vertices_total += len(dg["vertices"])
                        if "unassignedContext" in dg and dg["unassignedContext"]:
                            unassigned_ctx_pages += 1
                    pred = "\n\n".join(ch["content"] for ch in children)
                p, r, f, ov, np_, ng_ = prf1(pred, g)
                ps.append(p); rs.append(r); fs.append(f)
                tot_o += ov; tot_p += np_; tot_g += ng_
            micro_p = tot_o / tot_p if tot_p else 0.0
            micro_r = tot_o / tot_g if tot_g else 0.0
            micro_f1 = (2 * micro_p * micro_r / (micro_p + micro_r)) if (micro_p + micro_r) else 0.0
            return {
                "pages": len(gold_by_id),
                "macro_precision": round(sum(ps) / len(ps), 6) if ps else 0.0,
                "macro_recall": round(sum(rs) / len(rs), 6) if rs else 0.0,
                "macro_f1": round(sum(fs) / len(fs), 6) if fs else 0.0,
                "micro_f1": round(micro_f1, 6),
                "primary_kinds": dict(sorted(kinds.items())),
                "publisher_name_present": pub_present,
                "declared_language_present": lang_present,
                "no_source_map_count": no_source_map,
                "liveblog_pages_activated": liveblog_pages,
                "liveblog_updates_extracted": liveblog_updates_total,
                "nested_card_pages_activated": nested_card_pages,
                "nested_cards_detached": nested_cards_total,
                "unassigned_context_pages": unassigned_ctx_pages,
                "discussion_graph_vertices": forum_vertices_total,
                "wire_checks": wire,
            }

        cohort_results[cname] = {
            "kind": cohort["kind"],
            "manifest_sha256": cohort["digest"],
            "pages": len(cases),
            "default_markdown_exact_parity_vs_v130": f"{default_exact}/{len(cases)}",
            "default_markdown_v130": score_default(def_v130),
            "default_markdown_v140": score_default(def_v140),
            "split_cli_v130_flags": score_split(split_v130opts, wire130),
            "split_cli_v140_all_flags": score_split(split_v140opts, wire140),
        }

    return {
        "partition": partition,
        "cohorts": cohort_results,
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--partition", choices=("dev", "validation", "final"), required=True)
    ap.add_argument("--config", type=Path, required=True)
    ap.add_argument("--v130-bin", type=Path, required=True)
    ap.add_argument("--v140-bin", type=Path, required=True)
    ap.add_argument("--candidate-commit", required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--freeze-out", type=Path)
    ap.add_argument("--admission-root", type=Path)
    ap.add_argument("--prior-admission-root", type=Path)
    args = ap.parse_args()

    seals = load_v140_seals()
    cohorts = verify_v140_partition(args.config, args.partition, seals=seals)

    admission_identity = None
    if args.partition == "final":
        if not args.admission_root or not args.freeze_out:
            raise SystemExit("--admission-root and --freeze-out required for final")
        frozen = {
            "candidate_commit": args.candidate_commit,
            "v130_binary_sha256": sha256file(args.v130_bin),
            "v140_binary_sha256": sha256file(args.v140_bin),
            "seals_sha256": sha256file(Path(__file__).resolve().parent / "v140-corpus-seals.json"),
            "evaluator_sha256": sha256file(Path(__file__).resolve()),
        }
        priors = (args.prior_admission_root,) if args.prior_admission_root else ()
        admission_identity = admit_v140_final_once(frozen, cohorts, args.admission_root, prior_admission_roots=priors)
        args.freeze_out.parent.mkdir(parents=True, exist_ok=True)
        args.freeze_out.write_text(json.dumps({**frozen, "admission_identity": admission_identity}, indent=2) + "\n")

    report = evaluate_partition(args.partition, args.config, args.v130_bin, args.v140_bin)
    report["candidate_commit"] = args.candidate_commit
    report["v130_binary_sha256"] = sha256file(args.v130_bin)
    report["v140_binary_sha256"] = sha256file(args.v140_bin)
    if admission_identity:
        report["final_admission_identity"] = admission_identity

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(report, indent=2) + "\n")
    print(f"{args.partition}: wrote {args.out} sha256={sha256file(args.out)}")


if __name__ == "__main__":
    main()
