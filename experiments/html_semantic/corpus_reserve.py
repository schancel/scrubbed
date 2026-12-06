#!/usr/bin/env python3
"""Admit a fresh private reserve without invoking any extractor."""
import argparse
from collections import Counter, defaultdict
import gzip
import hashlib
import heapq
import json
from math import ceil
import os
from pathlib import Path
import re
import subprocess
import tarfile
from tempfile import TemporaryDirectory
from urllib.parse import urlsplit, urlunsplit

from lxml import html
from publicsuffix2 import get_sld

from corpus_manifest import PRESENCE, sha

MANIFEST_NAMES = {"manifest.json", "dev.json", "validation.json", "final.json",
                  "previous_holdout.json", "wcxb-dev.json", "wcxb-validation.json"}
FUNDUS_REV = "d43db54b2b393ae10a5114a2bddc512b11bf3227"
DANIEL_REV = "be875ce12ad9e23ef68ef7f3b0605db6d06bcdb1"
CHATNOIR_SHA = "ed4e57ecad343cdce51d06fa560c1f50965367ea6714cd08e85a439102bc4b1a"
CHATNOIR_REV = "36be6d9c4f96d3c613c21144c4d39e5d0cce93af"
TOKEN = re.compile(r"[\u3400-\u9fff\u3040-\u30ff]|[^\W_\u3400-\u9fff\u3040-\u30ff]+", re.UNICODE)
SKETCH_SIZE = 128
SIMILARITY = 0.80
RESTRICTED = re.compile(rb'["\'](?:isAccessibleForFree)["\']\s*:\s*(?:false|["\']false["\'])', re.IGNORECASE)


def domain_of(url):
    try:
        host = urlsplit(url or "").hostname or ""
    except ValueError:
        return None
    return get_sld(host.lower().strip("."), strict=True)


def normalized_url(url):
    if not url:
        return None
    try:
        p = urlsplit(url)
    except ValueError:
        return None
    if not p.hostname:
        return None
    return urlunsplit(("", p.netloc.lower(), p.path.rstrip("/") or "/", p.query, ""))


def family_proxy(domain):
    # Domain-label alias screen, not proof of publisher ownership.
    if not domain:
        return None
    first = domain.split(".")[0]
    return first if len(first) >= 4 and first not in {"news", "online", "daily", "media", "blog", "site"} else None


def ref_digest(text):
    return sha(" ".join(text.casefold().split()).encode())


def sketch(text):
    tokens = TOKEN.findall(text.casefold())
    if len(tokens) < 5:
        return frozenset()
    hashes = {int.from_bytes(hashlib.blake2b(" ".join(tokens[i:i+5]).encode(), digest_size=8).digest(), "big")
              for i in range(len(tokens)-4)}
    return frozenset(heapq.nsmallest(SKETCH_SIZE, hashes))


def similarity(a, b):
    sample = set(heapq.nsmallest(SKETCH_SIZE, a | b))
    if len(sample) < 10:
        return 0.0
    return len(sample & a & b) / len(sample)


class Exclusions:
    def __init__(self):
        self.domains, self.families, self.urls, self.html, self.references = (set() for _ in range(5))
        self.sketches = []
        self.inverted = defaultdict(list)

    def add_identity(self, domain, url, digest):
        if domain:
            self.domains.add(domain)
            proxy = family_proxy(domain)
            if proxy:
                self.families.add(proxy)
        u = normalized_url(url)
        if u:
            self.urls.add(u)
        if digest:
            self.html.add(digest.lower())

    def add_reference(self, text):
        digest = ref_digest(text)
        if digest in self.references:
            return
        self.references.add(digest)
        s = sketch(text)
        if len(s) >= 10:
            i = len(self.sketches)
            self.sketches.append(s)
            for h in s:
                self.inverted[h].append(i)

    def near_duplicate(self, s):
        if len(s) < 10:
            return False
        count = Counter(i for h in s for i in self.inverted.get(h, ()))
        # The union sample has at least max(len(s), len(other)) hashes
        # (both sketches are capped at SKETCH_SIZE). Therefore a qualifying
        # similarity needs at least ceil(threshold * that lower bound)
        # shared hashes. A fixed >=10 prefilter incorrectly misses short
        # sketches with 9/11 shared hashes, despite Jaccard above .80.
        return any(similarity(s, self.sketches[i]) >= SIMILARITY
                   for i, n in count.items()
                   if n >= ceil(SIMILARITY * max(len(s), len(self.sketches[i]))))


def file_sha(path):
    with path.open("rb") as stream:
        h = hashlib.sha256()
        for chunk in iter(lambda: stream.read(1024*1024), b""):
            h.update(chunk)
        return h.hexdigest()


def add_raw_identity(inventory, url, host, body, gold):
    raw = body.encode() if isinstance(body, str) else body
    inventory.add_identity(domain_of(url) or get_sld(host or "", strict=True), url, sha(raw) if raw else None)
    if raw:
        inventory.html.add(sha(raw.replace(b"\r\n",b"\n").replace(b"\r",b"\n")))
    if gold:
        inventory.add_reference(gold)


def original_source_inventory(old, old_cache, daniel_checkout):
    """Include original old raw dataset rows, even those excluded on import."""
    sources = []
    for p in sorted(old_cache.glob("webmainbench*.jsonl")):
        n = 0
        for line in p.open(encoding="utf-8"):
            r = json.loads(line); n += 1
            body = r.get("html")
            gold = r.get("groundtruth_content")
            if r.get("main_html"):
                try:
                    gold = " ".join(html.fromstring(r["main_html"]).itertext())
                except (ValueError, html.etree.LxmlError):
                    gold = None
            add_raw_identity(old,r.get("url"),None,body,gold)
        sources.append({"path":str(p.resolve()),"sha256":file_sha(p),"rows":n,"kind":"original-webmainbench"})
    for p in sorted(old_cache.glob("ispras-*.json")):
        data = json.loads(p.read_text(encoding="utf-8"))
        n = 0
        if isinstance(data,list):
            for r in data:
                n += 1
                labels = sorted(r["labels"],key=lambda v:v["globalOffsets"]["start"])
                gold = "\n\n".join(v["text"] for v in labels if "text" in v["hypertextlabels"] and v["text"].strip())
                add_raw_identity(old,r["url"],None,r["html"],gold)
        else:
            for group in data.values():
                for r in group:
                    n += 1
                    gold = "\n\n".join(dict.fromkeys(v["text"] for v in r["annotations"] if v["label"]=="text" and v["text"].strip()))
                    add_raw_identity(old,r["url"],None,r["html"],gold)
        sources.append({"path":str(p.resolve()),"sha256":file_sha(p),"rows":n,"kind":"original-ispras"})
    n=0
    for row,raw,gold in daniel_rows(daniel_checkout,{"Chinese":"zh"}):
        n+=1
        add_raw_identity(old,row.get("url"),row.get("host"),raw,gold)
    sources.append({"source_revision":DANIEL_REV,"rows":n,"kind":"original-daniel-chinese"})
    return sources


def manifests(root):
    return sorted(m for m in root.glob("*/*.json") if m.name in MANIFEST_NAMES)


def exclusion_inventory(old_cache, daniel):
    inventory = Exclusions()
    provenance = []
    seen_gold, seen_html = set(), set()
    paths = manifests(old_cache) + [daniel / f"{s}.json" for s in ("dev", "validation", "final")]
    for p in sorted(set(x.resolve() for x in paths)):
        raw = p.read_bytes()
        rows = json.loads(raw)
        if not isinstance(rows, list) or any(not isinstance(r, dict) or
            not {"path", "gold", "sha256"} <= r.keys() for r in rows):
            raise ValueError("malformed old corpus manifest")
        provenance.append({"path": str(p), "sha256": sha(raw), "rows": len(rows)})
        for r in rows:
            domain = r.get("registrable_domain") or domain_of(r.get("url")) or get_sld(r.get("host") or "", strict=True)
            inventory.add_identity(domain, r.get("url"), r["sha256"])
            gp = (p.parent / r["gold"]).resolve()
            hp = (p.parent / r["path"]).resolve()
            if gp not in seen_gold:
                seen_gold.add(gp)
                inventory.add_reference(gp.read_text(encoding="utf-8"))
            if hp not in seen_html:
                seen_html.add(hp)
                data = hp.read_bytes()
                inventory.html.add(sha(data))
                inventory.html.add(sha(data.replace(b"\r\n", b"\n").replace(b"\r", b"\n")))
    # Entire historical reserve source, including rows not admitted previously.
    p = old_cache/"final-news-2023"/"news_articles.json"
    raw = p.read_bytes()
    rows = json.loads(raw)
    provenance.append({"path": str(p.resolve()), "sha256": sha(raw), "rows": len(rows), "kind": "historical-reserve-source"})
    for r in rows:
        url = r["link"]
        inventory.add_identity(domain_of(url), url, None)
        inventory.add_reference(r["text"])
        hp = (p.parent/"html"/(r["html_file"]+".html")).resolve()
        if not hp.is_relative_to((p.parent/"html").resolve()):
            raise ValueError("historical reserve invalid path")
        if hp.is_file() and hp not in seen_html:
            seen_html.add(hp)
            data = hp.read_bytes()
            inventory.html.add(sha(data))
            inventory.html.add(sha(data.replace(b"\r\n", b"\n").replace(b"\r", b"\n")))
    return inventory, provenance


def pinned(checkout, revision):
    actual = subprocess.check_output(["git", "-C", str(checkout), "rev-parse", "HEAD"], text=True).strip()
    dirty = subprocess.check_output(["git", "-C", str(checkout), "status", "--porcelain"], text=True)
    if actual != revision or dirty:
        raise ValueError("upstream corpus checkout not pinned and clean")


def fundus_rows(checkout):
    pinned(checkout, FUNDUS_REV)
    data = checkout/"dataset"
    for key, r in sorted(json.loads((data/"ground_truth.json").read_text()).items()):
        if not re.fullmatch(r"[A-Za-z0-9_-]+\.html\.gz", key):
            raise ValueError("invalid Fundus archive identity")
        raw = gzip.decompress((data/"html"/key).read_bytes())
        yield {"dataset": "Fundus-2024", "dataset_id": key, "language": "en", "page_type": "article",
               "url": r["url"], "source_revision": FUNDUS_REV, "capture_date": r["crawl_date"],
               "publisher_label": key.rsplit("_",1)[0]}, raw, "\n\n".join(r["body"])


def daniel_rows(checkout, langs=None, skipped=None):
    pinned(checkout, DANIEL_REV)
    p = checkout/"corpora/Corpus_daniel_v2.1"
    langs = langs or {"English":"en", "Russian":"ru", "Greek":"el", "Polish":"pl"}
    for key, label in sorted(json.loads((p/"doc_lg.json").read_text()).items()):
        if label not in langs:
            continue
        if not re.fullmatch(r"\d{8}_[A-Za-z0-9.-]+_[0-9a-fA-F]{40,128}", key):
            if skipped is not None: skipped["DAnIEL-v2.1-new-language:invalid-capture"] += 1
            continue
        hp, gp = p/"html"/key, p/"reference"/key
        if not hp.is_file() or not gp.is_file() or hp.is_symlink() or gp.is_symlink():
            if skipped is not None: skipped["DAnIEL-v2.1-new-language:unpaired"] += 1
            continue
        chunks = []
        try:
            for fragment in html.fragments_fromstring(gp.read_text(encoding="utf-8")):
                values = [fragment] if isinstance(fragment, str) else [fragment.text_content(), fragment.tail or ""]
                chunks.extend(" ".join(v.split()) for v in values if v.strip())
        except (ValueError, UnicodeError, html.etree.LxmlError):
            if skipped is not None: skipped["DAnIEL-v2.1-new-language:invalid-reference"] += 1
            continue
        yield {"dataset":"DAnIEL-v2.1-new-language", "dataset_id":key, "language":langs[label],
               "page_type":"article","url":None,"host":key.split("_",2)[1].lower(),
               "source_revision":DANIEL_REV,"capture_date":key[:8]}, hp.read_bytes(), "\n\n".join(chunks)


def chatnoir_rows(combined):
    # Other combined subcorpora omit explicit source URLs; don't guess domains.
    for subset in ("cleaneval", "cleanportaleval"):
        path = combined/"ground-truth"/(subset+".jsonl")
        for line in path.open(encoding="utf-8"):
            r = json.loads(line)
            key = r["page_id"]
            if not re.fullmatch(r"[0-9a-fA-F]{64}", key):
                raise ValueError("invalid upstream archive identity")
            hp = combined/"html"/subset/(key+".html")
            if not hp.is_file():
                continue
            yield {"dataset": "ChatNoir-"+subset,"dataset_id":key,"language":None,"page_type":None,
                   "url":r.get("url"),"source_revision":CHATNOIR_REV}, hp.read_bytes(), r["plaintext"]


def ispras_rows(sources):
    for p in sorted(sources):
        lang = p.stem
        if lang not in {"am","bg","zh-tw","vi","th","uk"}:
            raise ValueError("unexpected new language")
        source_hash=file_sha(p)
        for group in json.loads(p.read_text(encoding="utf-8")).values():
            for r in group:
                def values(k):
                    return list(dict.fromkeys(v["text"] for v in r["annotations"]
                        if v["label"]==k and v["text"].strip()))
                def one(k):
                    v=values(k)
                    return v[0] if len(v)==1 else None
                body=r["html"].encode()
                gold="\n\n".join(values("text"))
                yield {"dataset":"ISPRAS-new-language","dataset_id":r["uuid"],"language":lang,
                       "page_type":"article","url":r["url"],"source_sha256":source_hash,
                       "metadata":{"title":one("title"),"author":"; ".join(values("author")) or None,
                                   "publish_date":one("publication_date"),"modified_date":one("modification_date")}},body,gold


def restricted_source(raw):
    # Only explicit machine-readable false access marker, not text containing
    # the word paywall; no recovery or inference of hidden content.
    return bool(RESTRICTED.search(raw))


def admit(old, streams, output):
    rows, rejected = [], Counter()
    accepted = Exclusions()
    for row, raw, text in streams:
        dataset = row["dataset"]
        dom = domain_of(row.get("url")) or get_sld(row.get("host") or "", strict=True)
        digest = sha(raw)
        normalized_html = sha(raw.replace(b"\r\n", b"\n").replace(b"\r", b"\n"))
        ref = ref_digest(text)
        proxy = family_proxy(dom)
        u = normalized_url(row.get("url"))
        reason = None
        if not dom:
            reason = "unknown-domain"
        elif dom in old.domains:
            reason = "historical-domain"
        elif proxy and proxy in old.families:
            reason = "historical-domain-label-alias"
        elif u and (u in old.urls or u in accepted.urls):
            reason = "url-duplicate"
        elif any(h in old.html or h in accepted.html for h in (digest, normalized_html)):
            reason = "html-duplicate"
        elif ref in old.references or ref in accepted.references:
            reason = "reference-duplicate"
        elif not text.strip() or not raw:
            reason = "empty-pair"
        elif restricted_source(raw):
            reason = "explicit-restricted-access"
        else:
            s = sketch(text)
            if old.near_duplicate(s) or accepted.near_duplicate(s):
                reason = "near-reference-duplicate"
        if reason:
            rejected[(dataset, reason)] += 1
            continue
        # Fresh reserve contains original publication bytes only; no fetch,
        # transformation or extractor output beyond upstream gold normalization.
        stem = f"reserve-{len(rows):05d}"
        (output/(stem+".html")).write_bytes(raw)
        (output/(stem+".gold.txt")).write_text(text, encoding="utf-8")
        row.update(path=stem+".html", gold=stem+".gold.txt", sha256=digest,
                   reference_sha256=sha(text.encode()), registrable_domain=dom,
                   publisher_family_proxy=proxy, partition="final", split="heldout",
                   style="Article" if row["page_type"] == "article" else None,
                   presence={k: True if k=="article" and row["page_type"]=="article" else None for k in PRESENCE},
                   label_basis="annotated-article" if row["page_type"]=="article" else "unknown-primary",
                   source_license="third-party research corpus; publisher rights not transferred")
        rows.append(row)
        accepted.add_identity(dom,row.get("url"),digest)
        accepted.html.add(normalized_html)
        accepted.add_reference(text)
    return rows, {f"{a}:{b}":n for (a,b),n in sorted(rejected.items())}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("old_cache", type=Path)
    p.add_argument("old_daniel", type=Path)
    p.add_argument("fundus_checkout", type=Path)
    p.add_argument("daniel_checkout", type=Path)
    p.add_argument("chatnoir_tar", type=Path)
    p.add_argument("output", type=Path)
    p.add_argument("--ispras-source",type=Path,action="append",default=[])
    args = p.parse_args()
    if args.output.resolve().is_relative_to(Path(__file__).resolve().parents[2]):
        p.error("private output must be outside repo")
    if file_sha(args.chatnoir_tar) != CHATNOIR_SHA:
        raise ValueError("ChatNoir source archive identity mismatch")
    old, source_manifests = exclusion_inventory(args.old_cache,args.old_daniel)
    source_manifests += original_source_inventory(old,args.old_cache,args.daniel_checkout)
    import itertools
    old_mask = os.umask(0o077)
    try:
        args.output.mkdir(mode=0o700,parents=True,exist_ok=False)
        skipped = Counter()
        # The extracted source tree is tied to the checked archive; never
        # accept an arbitrary mutable directory alongside an authentic tar.
        with TemporaryDirectory(dir=args.output.parent) as temp:
            with tarfile.open(args.chatnoir_tar) as archive:
                if any(not (m.isfile() or m.isdir()) for m in archive.getmembers()):
                    raise ValueError("unexpected archive entry kind")
                archive.extractall(temp,filter="data")
            rows, rejected = admit(old,itertools.chain(fundus_rows(args.fundus_checkout),
                daniel_rows(args.daniel_checkout,skipped=skipped),
                chatnoir_rows(Path(temp)/"combined"),ispras_rows(args.ispras_source)),args.output)
        rejected.update(skipped)
        data = json.dumps(rows,ensure_ascii=False,sort_keys=True,separators=(",",":")).encode()
        (args.output/"manifest.json").write_bytes(data)
        report = {"manifest_sha256":sha(data),"rows":len(rows),"domains":len({r["registrable_domain"] for r in rows}),
                  "datasets":dict(Counter(r["dataset"] for r in rows)),
                  "languages":dict(Counter(r["language"] or "unknown" for r in rows)),
                  "old_domains":len(old.domains),"old_source_manifests":source_manifests,
                  "old_unique_reference_hashes":len(old.references),"old_sketches":len(old.sketches),
                  "near_duplicate_method":f"bottom-{SKETCH_SIZE} 5-token shingle hash sample >= {SIMILARITY} estimated Jaccard",
                  "rejected":rejected,"source_revisions":{"fundus":FUNDUS_REV,"daniel":DANIEL_REV,
                  "chatnoir":CHATNOIR_REV,"chatnoir_tar_sha256":CHATNOIR_SHA,
                  "ispras":{p.stem:file_sha(p) for p in args.ispras_source}},
                  "final_extraction":"not run"}
        (args.output/"reserve-report.json").write_text(json.dumps(report,indent=2),encoding="utf-8")
        print(json.dumps({k:v for k,v in report.items() if k!="old_source_manifests"},indent=2))
    finally:
        os.umask(old_mask)


if __name__ == "__main__":
    main()
