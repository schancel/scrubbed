#!/usr/bin/env python3
"""Offline import of pinned DAnIEL v2.1 Chinese HTML/reference pairs.

No live article requests or extraction evaluation. Outputs contain third-party
source and annotated reference text; create a new private directory outside the
repository. The host is encoded in the capture filename; the original URL is
unavailable and remains null.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
from urllib.parse import urlsplit

from lxml import html
from publicsuffix2 import get_sld

SOURCE_REPO = "https://github.com/rundimeco/waddle"
SOURCE_REVISION = "be875ce12ad9e23ef68ef7f3b0605db6d06bcdb1"
CORPUS_PATH = Path("corpora/Corpus_daniel_v2.1")
MANIFEST_NAMES = {"manifest.json", "dev.json", "validation.json", "final.json",
                  "previous_holdout.json", "wcxb-dev.json", "wcxb-validation.json"}
PARTITIONS = ("dev", "validation", "final")


def digest(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def reference_hash(text):
    return digest(" ".join(text.casefold().split()))


def registered(host):
    return get_sld(host.strip(".").lower(), strict=True) if host else None


def reference_text(markup):
    # The supplied manually cleaned reference files use <p> delimiters.
    # Preserve all textual content and paragraph boundaries, not HTML tags.
    chunks = []
    for fragment in html.fragments_fromstring(markup):
        values = [fragment] if isinstance(fragment, str) else [
            fragment.text_content(), fragment.tail or ""]
        chunks.extend(" ".join(value.split()) for value in values if value.strip())
    return "\n\n".join(chunks)


def pinned_corpus(checkout):
    checkout = checkout.resolve()
    head = subprocess.check_output(["git", "-C", str(checkout), "rev-parse", "HEAD"], text=True).strip()
    if head != SOURCE_REVISION:
        raise ValueError(f"expected pinned WADDLE revision {SOURCE_REVISION}")
    dirty = subprocess.check_output(["git", "-C", str(checkout), "status", "--porcelain",
                                     "--untracked-files=all", "--", str(CORPUS_PATH)], text=True)
    if dirty:
        raise ValueError("pinned source corpus has local changes")
    return checkout / CORPUS_PATH


def discover_manifests(root):
    return sorted(m for m in root.glob("*/*.json") if m.name in MANIFEST_NAMES)


def file_sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def load_exclusions(manifests, original_reserve=None):
    domains, html_hashes, ref_hashes = set(), set(), set()
    provenance = []
    for m in sorted({m.resolve() for m in manifests}):
        data = json.loads(m.read_text(encoding="utf-8"))
        if not isinstance(data, list) or not all(
                isinstance(r, dict) and {"path", "gold", "sha256"} <= r.keys() for r in data):
            raise ValueError(f"malformed exclusion manifest: {m}")
        provenance.append({"manifest": str(m), "rows": len(data), "sha256": file_sha(m)})
        for row in data:
            for domain in (row.get("registrable_domain"), registered(row.get("host") or ""),
                           registered(urlsplit(row.get("url") or "").hostname or "")):
                if domain:
                    domains.add(domain.lower())
            value = row["sha256"]
            if not isinstance(value, str) or not re.fullmatch(r"[0-9a-fA-F]{64}", value):
                raise ValueError(f"invalid HTML digest in {m}")
            html_hashes.add(value.lower())
            # Hash reference bytes only for exclusion, never evaluate them.
            ref_hashes.add(reference_hash((m.parent / row["gold"]).read_text(encoding="utf-8")))
    if not provenance or not domains:
        raise ValueError("missing exclusion manifests or domains")
    if original_reserve is not None:
        # Protect the entire original reserve source as well as the imported
        # reserve manifests (some source rows may have been excluded earlier).
        rows = json.loads(original_reserve.read_text(encoding="utf-8"))
        for row in rows:
            domain = registered(urlsplit(row["link"]).hostname or "")
            if domain:
                domains.add(domain)
            ref_hashes.add(reference_hash(row["text"]))
            f = (original_reserve.parent / "html" / (row["html_file"] + ".html")).resolve()
            if not f.is_relative_to((original_reserve.parent / "html").resolve()):
                raise ValueError("invalid original-reserve path")
            if f.is_file():
                html_hashes.update((file_sha(f), digest(f.read_text(encoding="utf-8", errors="replace"))))
        provenance.append({"manifest": str(original_reserve), "rows": len(rows),
                           "sha256": file_sha(original_reserve), "kind": "original-reserve"})
    return domains, html_hashes, ref_hashes, provenance


def domain_partition(domain):
    bucket = int(digest(domain)[:8], 16) % 10
    return "final" if bucket == 0 else "validation" if bucket in (1, 2) else "dev"


def import_pairs(source, output, exclusions):
    existing_domains, existing_html, existing_gold, provenance = exclusions
    languages = json.loads((source / "doc_lg.json").read_text(encoding="utf-8"))
    cases, imported_domains = defaultdict(list), defaultdict(set)
    source_domains, used_html, used_gold = set(), set(), set()
    counts = Counter()
    old_mask = os.umask(0o077)
    try:
        output.mkdir(mode=0o700, parents=True, exist_ok=False)
        for capture, lang in sorted(languages.items()):
            if lang != "Chinese":
                continue
            counts["chinese_listed"] += 1
            if not re.fullmatch(r"\d{8}_[A-Za-z0-9.-]+_[0-9a-fA-F]{40,128}", capture):
                counts["invalid_capture_identity"] += 1
                continue
            hfile, gfile = source / "html" / capture, source / "reference" / capture
            if (not hfile.is_file() or not gfile.is_file()
                    or hfile.is_symlink() or gfile.is_symlink()):
                counts["unpaired"] += 1
                continue
            counts["paired"] += 1
            host = capture.split("_", 2)[1].lower()
            domain = registered(host)
            if not domain:
                counts["invalid_domain"] += 1
                continue
            source_domains.add(domain)
            if domain in existing_domains:
                counts["existing_domain"] += 1
                continue
            try:
                raw = hfile.read_bytes()
                body = raw.decode("utf-8")
                gold = reference_text(gfile.read_text(encoding="utf-8"))
            except (UnicodeDecodeError, html.etree.ParserError, ValueError):
                counts["invalid_pair"] += 1
                continue
            if not gold or not body:
                counts["empty_pair"] += 1
                continue
            h = hashlib.sha256(raw).hexdigest()
            # Older importers hashed UTF-8 text read with newline normalization.
            normalized_html = digest(body.replace("\r\n", "\n").replace("\r", "\n"))
            ref = reference_hash(gold)
            if h in existing_html or normalized_html in existing_html or ref in existing_gold:
                counts["existing_content"] += 1
                continue
            if h in used_html or normalized_html in used_html or ref in used_gold:
                counts["internal_duplicate"] += 1
                continue
            used_html.update((h, normalized_html))
            used_gold.add(ref)
            split = domain_partition(domain)
            imported_domains[split].add(domain)
            stem = f"zh-{len(cases[split]):04d}-{split}"
            (output / (stem + ".html")).write_bytes(raw)
            (output / (stem + ".gold.txt")).write_text(gold, encoding="utf-8")
            cases[split].append({
                "path": stem + ".html", "gold": stem + ".gold.txt",
                "split": "dev" if split == "dev" else "heldout",
                "dataset": "DAnIEL-v2.1", "style": "Article", "language": "zh",
                "host": host, "registrable_domain": domain, "url": None, "sha256": h,
                "dataset_id": capture, "source_revision": SOURCE_REVISION,
                "source_capture_date": capture[:8],
            })
        for i, split in enumerate(PARTITIONS):
            if imported_domains[split] & existing_domains:
                raise ValueError("existing domain crossing")
            if any(imported_domains[split] & imported_domains[other] for other in PARTITIONS[:i]):
                raise ValueError("partition domain crossing")
            (output / (split + ".json")).write_text(
                json.dumps(cases[split], ensure_ascii=False, indent=2), encoding="utf-8")
        report = {
            "dataset": "DAnIEL-v2.1", "source_revision": SOURCE_REVISION, "source_repo": SOURCE_REPO,
            "source_note": ("Manually cleaned reference, HTML capture 2011–2012. Top-level GPL-3.0 "
                            "repository; third-party publisher rights not transferred. Private local "
                            "evaluation only; do not redistribute source/gold. Full original URL absent; "
                            "host is source capture filename."),
            "exclude_manifest_count": len(provenance), "exclude_rows": sum(m["rows"] for m in provenance),
            "exclude_domain_count": len(existing_domains), "source_domains": len(source_domains),
            "counts": dict(counts),
            "partitions": {split: {"pages": len(cases[split]), "domains": len(imported_domains[split])}
                           for split in PARTITIONS},
            "exclusion_manifests": provenance,
            "validation": ("No extractor invoked; no final evaluation. Domain, exact HTML and "
                           "normalized gold disjointness checked."),
        }
        (output / "import-report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
        return report
    finally:
        os.umask(old_mask)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("checkout", type=Path, help="clean pinned WADDLE checkout")
    p.add_argument("output", type=Path, help="new private directory outside the repository")
    p.add_argument("--existing-root", type=Path, required=True)
    p.add_argument("--existing", type=Path, action="append", default=[],
                   help="additional exclusion manifest outside the standard cache root")
    a = p.parse_args()
    output = a.output.resolve()
    repo = Path(__file__).resolve().parents[2]
    if output.is_relative_to(repo) or output.is_relative_to(a.checkout.resolve()):
        p.error("private output must be outside both source and Scrubbed checkouts")
    reserve = a.existing_root / "final-news-2023" / "news_articles.json"
    report = import_pairs(pinned_corpus(a.checkout), output,
                          load_exclusions(discover_manifests(a.existing_root) + a.existing,
                                          reserve if reserve.is_file() else None))
    print(json.dumps({k: v for k, v in report.items() if k != "exclusion_manifests"},
                     ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
