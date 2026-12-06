#!/usr/bin/env python3
"""Zero-dependency PEP 427 platform wheel builder for `scrubbed`.

Bundles `libscrubbed.{so,dylib}` inside the `scrubbed` package directory so
`pip install scrubbed` works without a D compiler or manual `SCRUBBED_LIB_DIR`.
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import os
import zipfile
from pathlib import Path


def _record_entry(arcname: str, data: bytes) -> str:
    digest = base64.urlsafe_b64encode(hashlib.sha256(data).digest()).rstrip(b"=").decode("ascii")
    return f"{arcname},sha256={digest},{len(data)}"


def build_wheel(repo_root: Path, version: str, platform_tag: str, lib_path: Path, out_dir: Path) -> Path:
    if not lib_path.is_file():
        raise FileNotFoundError(f"Shared library not found: {lib_path}")

    dist_name = "scrubbed"
    wheel_name = f"{dist_name}-{version}-py3-none-{platform_tag}.whl"
    dist_info = f"{dist_name}-{version}.dist-info"
    out_dir.mkdir(parents=True, exist_ok=True)
    wheel_path = out_dir / wheel_name

    readme_text = (repo_root / "bindings" / "python" / "README.md").read_text(encoding="utf-8")
    metadata = (
        "Metadata-Version: 2.1\n"
        f"Name: {dist_name}\n"
        f"Version: {version}\n"
        "Summary: Python ctypes bindings for libscrubbed: mojibake repair, HTML main-content and structured extraction, PII scanning/redaction, and language detection.\n"
        "Home-page: https://schancel.github.io/scrubbed/\n"
        "Author: Shammah Chancellor\n"
        "License: MIT\n"
        "Project-URL: Homepage, https://schancel.github.io/scrubbed/\n"
        "Project-URL: Repository, https://github.com/schancel/scrubbed\n"
        "Project-URL: Issues, https://github.com/schancel/scrubbed/issues\n"
        "Project-URL: Changelog, https://github.com/schancel/scrubbed/blob/main/CHANGELOG.md\n"
        "Classifier: Development Status :: 4 - Beta\n"
        "Classifier: Intended Audience :: Developers\n"
        "Classifier: License :: OSI Approved :: MIT License\n"
        "Classifier: Operating System :: MacOS\n"
        "Classifier: Operating System :: POSIX :: Linux\n"
        "Classifier: Programming Language :: Python :: 3\n"
        "Classifier: Topic :: Text Processing\n"
        "Requires-Python: >=3.9\n"
        "Description-Content-Type: text/markdown\n"
        "\n"
        f"{readme_text}"
    ).encode("utf-8")

    wheel_meta = (
        "Wheel-Version: 1.0\n"
        "Generator: scrubbed-build-wheel\n"
        "Root-Is-Purelib: false\n"
        f"Tag: py3-none-{platform_tag}\n"
    ).encode("utf-8")

    files: list[tuple[str, bytes, int]] = [
        ("scrubbed/__init__.py", (repo_root / "bindings" / "python" / "scrubbed" / "__init__.py").read_bytes(), 0o644),
        ("scrubbed/_ffi.py", (repo_root / "bindings" / "python" / "scrubbed" / "_ffi.py").read_bytes(), 0o644),
        (f"scrubbed/{lib_path.name}", lib_path.read_bytes(), 0o755),
        (f"{dist_info}/LICENSE", (repo_root / "LICENSE").read_bytes(), 0o644),
        (f"{dist_info}/THIRD_PARTY_NOTICES.md", (repo_root / "THIRD_PARTY_NOTICES.md").read_bytes(), 0o644),
        (f"{dist_info}/METADATA", metadata, 0o644),
        (f"{dist_info}/WHEEL", wheel_meta, 0o644),
    ]

    records: list[str] = []
    with zipfile.ZipFile(wheel_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for arcname, data, mode in files:
            zi = zipfile.ZipInfo(arcname, date_time=(2026, 1, 1, 0, 0, 0))
            zi.compress_type = zipfile.ZIP_DEFLATED
            zi.external_attr = (0o100000 | mode) << 16
            zf.writestr(zi, data)
            records.append(_record_entry(arcname, data))

        record_name = f"{dist_info}/RECORD"
        records.append(f"{record_name},,")
        record_bytes = ("\n".join(records) + "\n").encode("utf-8")
        zi = zipfile.ZipInfo(record_name, date_time=(2026, 1, 1, 0, 0, 0))
        zi.compress_type = zipfile.ZIP_DEFLATED
        zi.external_attr = (0o100644) << 16
        zf.writestr(zi, record_bytes)

    return wheel_path


def main() -> None:
    parser = argparse.ArgumentParser(description="Build a binary Python wheel for scrubbed.")
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[3])
    parser.add_argument("--version", required=True)
    parser.add_argument("--platform-tag", required=True)
    parser.add_argument("--lib", type=Path, required=True)
    parser.add_argument("--out-dir", type=Path, required=True)
    args = parser.parse_args()

    wheel = build_wheel(args.repo_root, args.version, args.platform_tag, args.lib, args.out_dir)
    print(f"Built wheel: {wheel} ({os.path.getsize(wheel)} bytes)")


if __name__ == "__main__":
    main()
