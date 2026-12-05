#!/usr/bin/env python3
"""Actual local CLI structure options using authored content, never corpus input."""
import argparse
from pathlib import Path
import subprocess
import tempfile

HTML = """<html><head><title>Community library schedule</title></head><body><article>
<h1>Community library schedule</h1>
<p>The library reopened after repairs to its reading rooms and public meeting spaces.
Staff have scheduled additional information sessions about new services and opening times.
The municipal council shared this schedule at its latest public meeting.</p>
<table><caption>Opening times</caption><tr><th rowspan='2'>Branch</th><th>Hours</th></tr>
<tr><td>Weekdays</td></tr><tr><td>East</td><td>9 AM</td></tr></table>
<p>Residents may request additional information from staff at each branch. The library
will continue to publish updates while the renovations and schedules are evaluated.
A Persian sign uses می‌روم in the sample announcement.</p>
</article></body></html>"""


def invoke(binary, source, output, stage, options=(), success=True):
    proc = subprocess.run([str(binary), "run", "--input", str(source), "--output", str(output),
                           "--threads", "1", "--stage", "structure=" + stage, *options],
                          capture_output=True, timeout=60)
    if (proc.returncode == 0) != success:
        raise ValueError("unexpected structure CLI status")
    if success:
        files = [p for p in output.rglob("*") if p.is_file()]
        if len(files) != 1:
            raise ValueError("wrong ordinary extraction cardinality")
        return files[0].read_text()
    if output.exists() and any(p.is_file() for p in output.rglob("*")):
        raise ValueError("invalid option published partial output")
    return None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("--join-controls", action="store_true")
    args = parser.parse_args()
    candidate, baseline = args.candidate.resolve(), args.baseline.resolve()
    with tempfile.TemporaryDirectory(prefix="parallel-structure-cli-") as directory:
        root = Path(directory)
        source = root / "source"
        source.mkdir()
        (source / "page.html").write_text(HTML)
        for stage in ("html-markdown", "html-main-content-markdown"):
            def run(binary, label, options=(), success=True):
                return invoke(binary, source, root / f"{stage}-{label}", stage, options, success)

            base = run(baseline, "baseline-default")
            current = run(candidate, "candidate-default")
            disabled = run(candidate, "disabled", ("--stage-option", "gfm-table-spans=boolean:false"))
            enabled = run(candidate, "enabled", ("--stage-option", "gfm-table-spans=boolean:true"))
            assert base == current == disabled, "authored default table rendering changed"
            assert "| Weekdays |  |" in current and "|  | Weekdays |" in enabled, "span column alignment failed"
            assert "East" in enabled and "9 AM" in enabled and "Opening times" in enabled
            run(baseline, "baseline-unsupported", ("--stage-option", "gfm-table-spans=boolean:true"), success=False)
            run(candidate, "invalid-type", ("--stage-option", "gfm-table-spans=text:true"), success=False)
            if args.join_controls:
                with_join = run(candidate, "all-structure", (
                    "--stage-option", "gfm-headerless-tables=boolean:true",
                    "--stage-option", "gfm-table-spans=boolean:true",
                    "--stage-option", "preserve-join-controls=boolean:true"))
                assert "می‌روم" not in current and "می‌روم" in with_join
                assert "|  | Weekdays |" in with_join
                run(candidate, "invalid-join-type", ("--stage-option", "preserve-join-controls=text:true"), success=False)
            print(f"{stage}: explicit span opt-in, unchanged default, boolean validation, visible data and caption: PASS")


if __name__ == "__main__":
    main()
