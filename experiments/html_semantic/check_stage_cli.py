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

HTML = """<article><h1>EDITORIAL HEADLINE</h1>
<div itemprop="articleBody"><p>Editorial witnesses described the public meeting
and the proposed change. The local council published the details independently.</p>
<p>EDITORIAL QUOTATION remains with the article.</p></div>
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
    args = parser.parse_args()
    binary = str(args.binary.resolve())
    stage = ["--stage", "semantic-v1=html-semantic-split"]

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
        article = next(p for p in files if p.name.endswith("-article.md"))
        discussion = next(p for p in files if p.name.endswith("-discussion.md"))
        a, d = article.read_text(), discussion.read_text()
        assert "EDITORIAL HEADLINE" in a and "DISCUSSION ROOT" not in a
        assert "DISCUSSION ROOT" in d and "DISCUSSION NESTED" in d
        assert "EDITORIAL HEADLINE" not in d
        assert "Synthetic Author" in d and "Synthetic Nested" in d
        assert "UNRELATED NAV" not in a + d
        return {p.relative_to(output): p.read_bytes() for p in files}

    with tempfile.TemporaryDirectory(prefix="semantic-cli-authored-") as tmp:
        root = Path(tmp)
        source = root / "input"
        source.mkdir()
        (source / "page.html").write_text(HTML)
        normal = root / "normal"
        base = ["--input", str(source), "--threads", "1"]
        invoke([*base, "--output", str(normal), *stage])
        expected = verify_pair(normal)
        # Ordinary local rerun does not silently overwrite any derived files.
        invoke([*base, "--output", str(normal), *stage], success=False)
        assert verify_pair(normal) == expected

        omit = root / "omit"
        invoke([*base, "--output", str(omit), *stage,
                "--stage-option", "discussion-policy=text:omit"])
        assert len(list(omit.rglob("*.md"))) == 1
        assert "DISCUSSION ROOT" not in next(omit.rglob("*.md")).read_text()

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
            print("semantic manifest crash after first child publication, explicit retry: PASS")

        incompatible = root / "terminal"
        invoke([*base, "--output", str(incompatible), *stage,
                "--stage", "publish=document-metadata-publish"], success=False)
        assert not incompatible.exists()

        original = (json.dumps({"text": HTML}) + "\n").encode()
        unsupported = invoke(["--input", "-", "--output", "-", "--jsonl-fields", "text",
                              "--dataset-namespace", "semantic-test", "--source-key", "authored",
                              *stage], data=original, success=False)
        assert not unsupported.stdout, "unsupported fanout must not publish a partial JSONL record"

        print("semantic CLI split, omit, ordinary collision refusal, manifest replay, terminal guard, JSONL refusal: PASS")


if __name__ == "__main__":
    main()
