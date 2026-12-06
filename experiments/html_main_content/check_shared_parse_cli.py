#!/usr/bin/env python3
"""Real CLI smoke for opt-in shared parsing; all fixtures authored."""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile


def run(binary: Path, root: Path, source: Path, stage: str, mode: str, expected: int):
    out = root / f"{source.stem}-{stage}-{mode}.txt"
    sidecar = root / f"{source.stem}-{stage}-{mode}.json"
    cmd = [str(binary), "run", "--input", str(source), "--output", str(out),
           "--sidecar-output", str(sidecar), "--threads", "1"]
    if mode == "sequential":
        cmd += ["--stage", "annotation=html-metadata-annotate"]
    cmd += ["--stage", f"extract={stage}"]
    if mode == "fused":
        cmd += ["--stage-option", "annotate-source-metadata=boolean:true"]
    elif mode == "disabled":
        cmd += ["--stage-option", "annotate-source-metadata=boolean:false"]
    cmd += ["--stage", "publish=document-metadata-publish"]
    result = subprocess.run(cmd, capture_output=True, check=False)
    if result.returncode != expected:
        raise RuntimeError(f"unexpected CLI exit {stage}/{mode}: "
                           f"{result.returncode}, expected {expected}")
    if expected != 0:
        if out.exists() or sidecar.exists():
            raise RuntimeError("failed extraction unexpectedly published artifacts")
        return None
    return (out.read_bytes(), sidecar.read_bytes())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    args = parser.parse_args()
    binary = args.binary.resolve(strict=True)
    with tempfile.TemporaryDirectory(prefix="scrubd-shared-cli-") as directory:
        root = Path(directory)
        body = "A substantive source editorial report presents the municipal proposal. " * 18
        head = '<head><title>Authored Source Title</title><meta property="og:site_name" content="Authored Publisher"></head>'
        selected = root / "selected.html"
        selected.write_text(head + f"<body><article><h1>Story</h1><p>{body}</p><p>{body}</p></article></body>")
        abstain = root / "abstain.html"
        abstain.write_text(head + "<nav>Home Contact</nav>")
        for stage in ("html-main-content", "html-main-content-markdown"):
            reference = run(binary, root, selected, stage, "sequential", 0)
            fused = run(binary, root, selected, stage, "fused", 0)
            default = run(binary, root, selected, stage, "default", 0)
            disabled = run(binary, root, selected, stage, "disabled", 0)
            if reference != fused or default != disabled or default[0] != fused[0]:
                raise RuntimeError("CLI artifact byte parity failed")
            if (b"Authored Source Title" not in fused[1] or
                    b"html-metadata-annotate" not in fused[1] or
                    b"Authored Source Title" in default[1]):
                raise RuntimeError("metadata authority/default not proved")
            for mode in ("sequential", "fused"):
                run(binary, root, abstain, stage, mode, 1)
    print(json.dumps({"stages": 2, "success_cli_runs": 8,
                      "selector_quarantine_cli_runs": 4, "parity_verified": True}))


if __name__ == "__main__":
    main()
