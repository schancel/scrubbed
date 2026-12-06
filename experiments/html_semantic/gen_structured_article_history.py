"""Source-only audit of existing *development* structured articleBody declarations.

No extractor output informs the source annotations. Corpus paths and raw gold
stay in a caller-provided private file. Only exact hashes and aggregate
counts should be published. This diagnostic never reads held-out manifests.
"""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import subprocess
from urllib.parse import urlsplit

from lxml import html

SCHEMA = ("https://schema.org/", "http://schema.org/")


def hash_bytes(b):
    return hashlib.sha256(b).hexdigest()


def distinct_object(pairs):
    result = dict(pairs)
    if len(result) != len(pairs):
        raise ValueError("ambiguous source keys")
    return result


def local_type(value, compact):
    if not isinstance(value, str):
        return None
    for prefix in SCHEMA:
        if value.startswith(prefix):
            return value[len(prefix):]
    return value if compact else None


def prop(node, key, compact):
    keys = tuple(k for k in ((key,) if compact else ()) + tuple(p + key for p in SCHEMA)
                 if k in node)
    if len(keys) > 1:
        raise ValueError("conflicting spellings")
    return node.get(keys[0]) if keys else None


def canonical_claims(node, compact, canonical, allow_missing=False):
    if not canonical:
        return False
    claims = []
    declared_url = prop(node, "url", compact)
    if declared_url is not None:
        claims.append(declared_url == canonical)
    main_entity_of = prop(node, "mainEntityOfPage", compact)
    if main_entity_of is not None:
        if isinstance(main_entity_of, dict):
            # A source WebPage reference may have an explicit exact ID.
            main_entity_of = (main_entity_of.get("@id") if
                              local_type(main_entity_of.get("@type", "WebPage"), compact) in ("WebPage", None)
                              else None)
        claims.append(main_entity_of == canonical)
    ident = node.get("@id")
    if ident is not None:
        if not isinstance(ident, str):
            claims.append(False)
        else:
            claims.append(ident == canonical or
                          ident.startswith(canonical + "#") and len(ident.split("#")) == 2 and
                          bool(ident.rsplit("#", 1)[1]))
    return all(claims) and (bool(claims) or allow_missing)


def source_audit(raw):
    tree = html.fromstring(raw)
    links = tree.xpath("//link[contains(concat(' ',normalize-space(@rel),' '),' canonical ')]")
    canonical = None
    if len(links) == 1 and links[0].getparent().tag == "head":
        url = links[0].get("href", "")
        parsed = urlsplit(url)
        if parsed.scheme in ("http", "https") and parsed.hostname and not parsed.fragment:
            canonical = url
    labels = []
    counts = Counter()
    for script in tree.xpath("//script[@type='application/ld+json']"):
        try:
            data = json.loads(script.text or "", object_pairs_hook=distinct_object)
        except (ValueError, TypeError):
            continue
        head = script.getparent().tag == "head"

        def visit(value, compact=False, outer_compatible=True):
            if isinstance(value, list):
                for child in value:
                    visit(child, compact, outer_compatible)
                return
            if not isinstance(value, dict):
                return
            if "@context" in value:
                if value["@context"] not in ("https://schema.org", "https://schema.org/",
                                              "http://schema.org", "http://schema.org/"):
                    outer_compatible = False
                else:
                    compact = True
            types = value.get("@type")
            types = types if isinstance(types, list) else [types]
            types = {local_type(t, compact) for t in types}
            try:
                payload = prop(value, "articleBody", compact)
                generic = bool(types & {"Article", "BlogPosting"}) and types <= {
                    "Article", "BlogPosting", "CreativeWork", "Thing"
                }
                page_identity = canonical_claims(value, compact, canonical)
            except ValueError:
                return
            if isinstance(payload, str) and len(payload) > 100:
                if generic:
                    counts["genericObserved"] += 1
                    if not head:
                        counts["genericOutsideHead"] += 1
                    elif not outer_compatible:
                        counts["genericForeignContext"] += 1
                    elif not page_identity:
                        counts["genericIdentityUnknownOrConflict"] += 1
                    else:
                        labels.append({"type": "BlogPosting" if "BlogPosting" in types else "Article",
                                       "source_payload": payload})
                        counts["genericSourcePositive"] += 1
                elif types & {"DiscussionForumPosting", "Comment", "Product"}:
                    counts["foreignTypedBody"] += 1
            if not value.get("@type") or types == {"WebPage"}:
                try:
                    compatible = outer_compatible and canonical_claims(value, compact, canonical, allow_missing=True)
                    children = value.get("@graph")
                    main = prop(value, "mainEntity", compact)
                except ValueError:
                    return
                for child in (children, main):
                    if child is not None:
                        visit(child, compact, compatible)
        visit(data)
    return labels, counts


def annotate(corpus_roots, output):
    dedup = set()
    cases = []
    counts = Counter()
    for root in corpus_roots:
        manifest = json.loads((root / "manifest.json").read_bytes())
        rows = sorted((x for x in manifest if x.get("split") == "dev"),
                      key=lambda x: x["sha256"])[:1000]
        for row in rows:
            sha = row["sha256"]
            if sha in dedup:
                counts["duplicates"] += 1
                continue
            dedup.add(sha)
            raw = (root / row["path"]).read_bytes()
            if hash_bytes(raw) != sha:
                raise ValueError("Private benchmark input hash mismatch")
            counts["examined"] += 1
            if b"articleBody" not in raw:
                continue
            try:
                labels, observed = source_audit(raw)
            except (ValueError, TypeError, html.etree.ParserError):
                counts["sourceParseSkipped"] += 1
                continue
            counts.update(observed)
            if not observed:
                continue
            cases.append({"path":str((root / row["path"]).resolve()), "sha256":sha,
                          "gold":labels, "observed":dict(observed), "partition":"dev"})
    output.write_text(json.dumps({"cases":cases, "counts":dict(counts)}, ensure_ascii=False))
    return {"annotation_sha256":hash_bytes(output.read_bytes()), "counts":dict(counts),
            "candidate_cases":len(cases)}


def evaluate(annotation, probe, enable):
    raw = annotation.read_bytes()
    source = json.loads(raw)
    cases = source["cases"]
    if any(c["partition"] != "dev" or hash_bytes(Path(c["path"]).read_bytes()) != c["sha256"]
           for c in cases):
        raise ValueError("Nondevelopment or invalid source evidence")
    try:
        p = subprocess.run([str(probe), *(["--generalize-declared-controls"] if enable else []),
                            *(c["path"] for c in cases)], capture_output=True, check=True, timeout=180)
        observed = [json.loads(line) for line in p.stdout.splitlines()]
    except (subprocess.SubprocessError, ValueError, OSError):
        raise RuntimeError("Private native structured-body audit failed") from None
    if len(observed) != len(cases):
        raise ValueError("Native row count mismatch")
    counts = Counter(cases=len(cases))
    for case, obs in zip(cases, observed):
        expected = Counter((g["type"],g["source_payload"]) for g in case["gold"])
        actual = Counter((r.get("sourceObjectType"),r["payload"]) for r in obs.get("representations", [])
                         if r.get("sourceOwnerEvidence") == "declaredCanonicalPage")
        matched = expected & actual
        counts["expected"] += sum(expected.values())
        counts["emitted"] += sum(actual.values())
        counts["exact"] += sum(matched.values())
        counts["unmatchedEmitted"] += sum((actual - expected).values())
        counts["missing"] += sum((expected - actual).values())
        counts["abstentions"] += bool(obs.get("status"))
        counts["wrongPhysicalOwner"] += sum(
            r.get("sourceOwnerEvidence") == "declaredCanonicalPage" and
            (r.get("sourceArticleRoot") is not None or not isinstance(r.get("sourcePageCanonicalNode"),int))
            for r in obs.get("representations", []))
    return {"annotation_sha256":hash_bytes(raw),"probe_sha256":hash_bytes(probe.read_bytes()),
            "generalize":enable,"counts":dict(counts)}


if __name__ == "__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("annotation",type=Path)
    parser.add_argument("--corpus",type=Path,action="append")
    parser.add_argument("--probe",type=Path)
    parser.add_argument("--enable",action="store_true")
    args=parser.parse_args()
    if args.corpus:
        print(json.dumps(annotate(args.corpus,args.annotation),sort_keys=True))
    elif args.probe:
        print(json.dumps(evaluate(args.annotation,args.probe,args.enable),sort_keys=True))
    else:
        parser.error("specify --corpus or --probe")
