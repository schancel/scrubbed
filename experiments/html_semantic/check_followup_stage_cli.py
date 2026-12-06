#!/usr/bin/env python3
"""Explicit local CLI fanout smoke using only authored synthetic HTML.

Run against a built experimental binary; contains no corpus files, network,
or external data. Reports check counts, not emitted text.
"""
import argparse
import json
from pathlib import Path
import sqlite3
import subprocess
import tempfile

from generalization_resource_modes import flags_for_mask, post_flags_for_mask

HTML = """<article><h1>EDITORIAL HEADLINE</h1>
<div itemprop="articleBody"><p>Editorial witnesses described the public meeting
and the proposed change. The local council published the details independently.</p>
<p>EDITORIAL QUOTATION remains with the article. Council representatives published
their proposed schedule after the meeting. Several residents requested additional
information about road closures and the timetable for repairs.</p>
<p>The local library will host another public meeting next week to explain the
proposal and answer questions. Written feedback can also be submitted before
the end of the month, when the council plans to consider revisions.</p></div>
<section class="comments"><div itemscope itemtype="https://schema.org/Comment">
<span itemprop="author">Synthetic Author</span><time datetime="2026-01-01T12:00:00Z">12:00</time>
<p>DISCUSSION ROOT reply about the public meeting.</p><div class="replies">
<div itemscope itemtype="https://schema.org/Comment"><span itemprop="author">Synthetic Nested</span>
<time datetime="2026-01-01T13:00:00Z">13:00</time><p>DISCUSSION NESTED answer to the preceding reply.</p>
</div></div></div></section></article><nav>UNRELATED NAV</nav>"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("--manifest-hook", type=Path, help="separate ManifestCliHarness binary")
    parser.add_argument("--table-spans", action="store_true",
                        help="run with explicitly enabled GFM headerless and span options")
    parser.add_argument("--structure-all", action="store_true",
                        help="also preserve join controls in the opt-in table/body rendering")
    parser.add_argument("--fused", action="store_true", help="enable source metadata in the ownership stage")
    parser.add_argument("--ownership-all", action="store_true",
                        help="enable all source-ownership evidence types independently of structure flags")
    parser.add_argument("--generalized-mask", type=int, default=None,
                        help="enable selected separately accepted generalization flags; requires --ownership-all")
    parser.add_argument("--post-mask", type=int, default=None, help="post-release opt-in mask; requires --ownership-all")
    parser.add_argument("--stage", choices=("html-semantic-split", "html-discussion-split", "html-ownership-split"),
                        default="html-discussion-split")
    args = parser.parse_args()
    if (args.fused or args.ownership_all) and args.stage != "html-ownership-split":
        parser.error("ownership flags require the ownership stage")
    if args.post_mask is not None and args.generalized_mask is not None:
        parser.error("choose one mask namespace")
    if (args.generalized_mask is not None or args.post_mask is not None) and not args.ownership_all:
        parser.error("generalization mask requires all prior ownership options")
    try:
        generalized_flags = (post_flags_for_mask(args.post_mask) if args.post_mask is not None else
                             flags_for_mask(args.generalized_mask if args.generalized_mask is not None else 0))
    except ValueError as error:
        parser.error(str(error))
    binary = str(args.binary.resolve())
    stage = ["--stage", "semantic-v1=" + args.stage]
    html = HTML
    table_options = []
    config_options = {}
    if args.table_spans or args.structure_all:
        table_options = ["--stage-option", "gfm-headerless-tables=boolean:true",
                         "--stage-option", "gfm-table-spans=boolean:true"]
        config_options = {"gfm-headerless-tables": True, "gfm-table-spans": True}
        if args.structure_all:
            table_options += ["--stage-option", "preserve-join-controls=boolean:true"]
            config_options["preserve-join-controls"] = True
            html = html.replace("after the meeting.", "after the meeting. می‌روم", 1)
            html = html.replace("DISCUSSION ROOT reply", "DISCUSSION ROOT می‌روم reply", 1)
        stage += table_options
        table = ("<table><caption>EDITORIAL TIMETABLE</caption><tr><th rowspan='2'>A</th>"
                 "<th>B</th></tr><tr><td>C</td></tr></table>")
        html = html.replace("</p></div>\n<section class=", "</p>" + table + "</div>\n<section class=", 1)
        assert table in html
    if args.fused or args.ownership_all:
        config_options["annotate-source-metadata"] = True
    if args.ownership_all:
        config_options.update({
            "owned-editorial": True, "include-alternates": True,
            "include-region-evidence": True, "include-discussion-graph": True})
    for name in generalized_flags:
        config_options[name] = True
    for name in ("annotate-source-metadata", "owned-editorial", "include-alternates",
                 "include-region-evidence", "include-discussion-graph", *generalized_flags):
        if config_options.get(name):
            stage += ["--stage-option", name + "=boolean:true"]
    primary_suffixes = (("-article.md", "-other.md") if args.stage == "html-ownership-split" else
                        ("-other.md",) if args.stage == "html-discussion-split" else ("-article.md",))

    def invoke(arguments, data=None, success=True, executable=binary):
        p = subprocess.run([executable, "run", *arguments], input=data,
                           capture_output=True, timeout=60)
        if (p.returncode == 0) != success:
            # Never dump private process output if this script is repurposed.
            raise RuntimeError(f"unexpected CLI status {p.returncode}")
        return p

    def verify_pair(output):
        files = sorted(p for p in output.rglob("*") if p.is_file())
        assert len(files) == 2, "expected exactly two independently emitted files"
        article = next(p for p in files if p.name.endswith(primary_suffixes))
        discussion = next(p for p in files if p.name.endswith("-discussion.md"))
        a, d = article.read_text(), discussion.read_text()
        expected_editorial = "EDITORIAL QUOTATION" if args.stage != "html-semantic-split" else "EDITORIAL HEADLINE"
        assert expected_editorial in a and "DISCUSSION ROOT" not in a
        assert "DISCUSSION ROOT" in d and "DISCUSSION NESTED" in d
        assert "EDITORIAL HEADLINE" not in d
        assert "Synthetic Author" in d and "Synthetic Nested" in d
        assert "UNRELATED NAV" not in a + d
        if args.table_spans or args.structure_all:
            assert "|  | C |" in a and "| C |  |" not in a
            assert "EDITORIAL TIMETABLE" in a and "EDITORIAL TIMETABLE" not in d
        if args.structure_all:
            assert "می‌روم" in a and "می‌روم" in d
        return {p.relative_to(output): p.read_bytes() for p in files}

    with tempfile.TemporaryDirectory(prefix="semantic-cli-authored-") as tmp:
        root = Path(tmp)
        source = root / "input"
        source.mkdir()
        (source / "page.html").write_text(html)
        normal = root / "normal"
        base = ["--input", str(source), "--threads", "1"]
        invoke([*base, "--output", str(normal), *stage])
        expected = verify_pair(normal)
        # Ordinary local rerun does not silently overwrite any derived files.
        invoke([*base, "--output", str(normal), *stage], success=False)
        assert verify_pair(normal) == expected

        omit = root / "omit"
        if args.stage == "html-semantic-split":
            invoke([*base, "--output", str(omit), *stage,
                    "--stage-option", "discussion-policy=text:omit"])
            assert len(list(omit.rglob("*.md"))) == 1
            assert "DISCUSSION ROOT" not in next(omit.rglob("*.md")).read_text()
        else:
            # Independent extraction is itself explicit opt-in, and has no
            # inherited semantic omit option. Unknown options fail closed.
            invoke([*base, "--output", str(omit), *stage,
                    "--stage-option", "discussion-policy=text:omit"], success=False)
            assert not omit.exists()

        if args.stage != "html-semantic-split":
            # The compatibility projection should match the old selector.
            # New ownership selection can differ, but must be identical
            # on the same editorial source with its discussion removed.
            # No discussion produces the same visible Markdown as the
            # currently selected legacy article path; opt-in naming differs.
            clean_source = root / "clean-source"
            clean_source.mkdir()
            plain = html[:html.index('<section class="comments">')] + "</article>"
            (clean_source / "page.html").write_text(plain)
            clean = root / "clean-discussion"
            clean_base = root / "clean-legacy"
            invoke(["--input", str(clean_source), "--threads", "1", "--output", str(clean), *stage])
            invoke(["--input", str(clean_source), "--threads", "1", "--output", str(clean_base),
                    "--stage", "legacy=html-main-content-markdown", *table_options])
            recovered = [f.read_bytes() for f in clean.rglob("*") if f.is_file()]
            legacy = [f.read_bytes() for f in clean_base.rglob("*") if f.is_file()]
            assert len(recovered) == len(legacy) == 1
            if not args.ownership_all:
                assert recovered == legacy
            else:
                primary = next(body for name, body in expected.items()
                               if name.name.endswith(primary_suffixes))
                assert recovered[0] == primary, "comment-free owned editorial differs from mixed editorial"

        durable = root / "durable"
        db = root / "manifest.db"
        durable_cmd = [*base, "--output", str(durable), *stage, "--manifest", str(db)]
        invoke(durable_cmd)
        assert verify_pair(durable) == expected
        invoke(durable_cmd)
        assert verify_pair(durable) == expected
        with sqlite3.connect(db) as conn:
            assert conn.execute("SELECT count(*) FROM final_event WHERE state='committed'").fetchone() == (2,)
            assert conn.execute("SELECT count(*) FROM root_state WHERE state='complete'").fetchone() == (1,)

        journal = root / "errors.db"
        initialized = subprocess.run([binary, "errors-init", "--journal", str(journal)],
                                     capture_output=True, timeout=30)
        assert initialized.returncode == 0
        journal_output = root / "journal-output"
        journal_cmd = [*base, "--output", str(journal_output), *stage,
                       "--error-journal", str(journal)]
        invoke(journal_cmd)
        assert verify_pair(journal_output) == expected
        invoke(journal_cmd)
        assert verify_pair(journal_output) == expected

        if args.manifest_hook:
            # Deterministically interrupt after the first output publication,
            # before its DB commit and before the second child. The release
            # binary never contains these harness-only kill checkpoints.
            import signal
            hook = str(args.manifest_hook.resolve())
            interrupted = root / "interrupted"
            crash_db = root / "crash.db"
            command = [*base, "--output", str(interrupted), *stage, "--manifest", str(crash_db)]
            marker = Path(str(crash_db) + ".kill-after-first-publish")
            marker.touch()
            stopped = invoke(command, success=False, executable=hook)
            marker.unlink()
            assert stopped.returncode == -signal.SIGKILL
            assert len(list(interrupted.rglob("*.md"))) == 1
            # Opening the durable ledger resolves pending intents to
            # uncertain. Until recovery, both event rows remain planned.
            invoke(command, success=False, executable=hook)
            with sqlite3.connect(crash_db) as conn:
                assert conn.execute("SELECT count(*) FROM final_event WHERE state='uncertain'").fetchone() == (1,)
            invoke([*command, "--manifest-retry"], executable=hook)
            assert verify_pair(interrupted) == expected
            with sqlite3.connect(crash_db) as conn:
                assert conn.execute("SELECT count(*) FROM final_event WHERE state='committed'").fetchone() == (2,)
                assert conn.execute("SELECT count(*) FROM root_state WHERE state='complete'").fetchone() == (1,)
            print(f"{args.stage} manifest crash after first child publication, explicit retry: PASS")

        incompatible = root / "terminal"
        invoke([*base, "--output", str(incompatible), *stage,
                "--stage", "publish=document-metadata-publish"], success=False)
        assert not incompatible.exists()

        original = (json.dumps({"text": html}) + "\n").encode()
        unsupported = invoke(["--input", "-", "--output", "-", "--jsonl-fields", "text",
                              "--dataset-namespace", "semantic-test", "--source-key", "authored",
                              *stage], data=original, success=False)
        assert not unsupported.stdout, "unsupported fanout must not publish a partial JSONL record"

        # The shipped v4 extractor registry has no raw-HTML route. An
        # HTML pass action bypasses common stages by contract and must
        # preserve the unchanged source, not pretend to execute fanout.
        v4_input = root / "v4-input"
        v4_input.mkdir()
        raw = "<!DOCTYPE html><html><body>" + html + "</body></html>"
        (v4_input / "page.html").write_text(raw)
        v4_spec = json.loads((Path(__file__).resolve().parents[2] /
                              "scrubbed.dispatch.example.json").read_text())
        v4_spec["common"]["stages"] = [{"id": "semantic-v1",
            "implementation": args.stage, "options": config_options, "filters": []}]
        actions = v4_spec["dispatch"]["actions"]
        html_index = next(i for i, action in enumerate(actions) if action["outcome"] == "html")
        actions[html_index] = {"outcome": "html", "action": "pass", "reason": "authored-smoke"}
        config = root / "v4.json"
        config.write_text(json.dumps(v4_spec))
        v4_output = root / "v4-output"
        invoke(["--input", str(v4_input), "--output", str(v4_output),
                "--config", str(config), "--threads", "1"])
        assert (v4_output / "page.html").read_text() == raw
        assert len([f for f in v4_output.rglob("*") if f.is_file()]) == 1
        actions[html_index] = {"outcome": "html", "action": "route", "route": "text"}
        config.write_text(json.dumps(v4_spec))
        bad_v4_output = root / "v4-rejected"
        invoke(["--input", str(v4_input), "--output", str(bad_v4_output),
                "--config", str(config), "--threads", "1"], success=False)
        assert not bad_v4_output.exists()
        print(f"{args.stage} v4 common-stage inventory: HTML pass bypasses fanout, incompatible raw route refused")

        print(f"{args.stage} CLI split, option contract, ordinary collision refusal, manifest/journal replay, terminal guard, JSONL refusal: PASS")


if __name__ == "__main__":
    main()
