#!/usr/bin/env python3
"""v1.4.0 independent corpus custody verification and one-shot final admission guard."""
from __future__ import annotations

import fcntl
import hashlib
import json
import os
import re
from pathlib import Path

from corpus_reserve import family_proxy, normalized_url, ref_digest, sketch
from run_followup_final import verify_case_bytes

HERE = Path(__file__).resolve().parent
SEALS_PATH = HERE / "v140-corpus-seals.json"
PRIOR_SEALS_PATH = HERE / "post-release-corpus-seals.json"
HEX64 = re.compile(r"^[0-9a-f]{64}$")


def load_v140_seals(path: Path = SEALS_PATH) -> dict:
    raw = path.read_text(encoding="utf-8")
    if any(tok in raw for tok in ("http://", "https://", "/Users/", "/home/")):
        raise ValueError("public seal registry must not contain URLs or private paths")
    data = json.loads(raw)
    if set(data) != {"dev", "validation", "final"}:
        raise ValueError("v1.4.0 seal registry requires exact dev/validation/final partitions")
    seen_hashes = set()
    for part, cohorts in data.items():
        if not isinstance(cohorts, dict) or not cohorts:
            raise ValueError(f"empty v1.4.0 partition {part}")
        for name, meta in cohorts.items():
            h = meta.get("sha256", "")
            if not HEX64.fullmatch(h):
                raise ValueError(f"invalid seal sha256 for {part}/{name}")
            if h in seen_hashes:
                raise ValueError(f"duplicate manifest seal {h}")
            seen_hashes.add(h)
    return data


def verify_v140_partition(config_path: Path, partition: str, seals: dict | None = None) -> dict:
    all_seals = seals if seals is not None else load_v140_seals()
    expected = {name: (v["kind"], v["sha256"]) for name, v in all_seals[partition].items()}
    items = json.loads(Path(config_path).read_bytes())
    if not isinstance(items, list) or len(items) != len(expected):
        raise ValueError(f"wrong cohort count for {partition}")

    result = {}
    seen_sha = set()
    family_cohort = {}
    domain_cohort = {}
    proxy_cohort = {}

    for item in items:
        name = item["name"]
        if name not in expected or name in result:
            raise ValueError(f"unexpected or duplicate cohort {name}")
        kind, digest = expected[name]
        mpath = Path(item["manifest"]).resolve(strict=True)
        raw = mpath.read_bytes()
        if item["kind"] != kind or item["manifest_sha256"] != digest or hashlib.sha256(raw).hexdigest() != digest:
            raise ValueError(f"seal mismatch for {partition}/{name}")
        cases = json.loads(raw)
        if not isinstance(cases, list) or not cases:
            raise ValueError(f"empty cohort {partition}/{name}")

        for c in cases:
            if c.get("partition") != partition:
                raise ValueError(f"case partition mismatch in {partition}/{name}")
            if kind == "mixed" and c.get("discussion_scope") != "complete-visible-capture":
                raise ValueError(f"incomplete forum capture in {partition}/{name}")
            verify_case_bytes(c, mpath.parent, kind == "mixed")
            h = c["sha256"]
            if h in seen_sha:
                raise ValueError(f"duplicate raw html hash within {partition}")
            seen_sha.add(h)

            fam = c["publisher_family"]
            dom = c["registrable_domain"]
            px = family_proxy(dom)
            if fam in family_cohort and family_cohort[fam] != name:
                raise ValueError(f"cross-cohort publisher family in {partition}")
            if dom in domain_cohort and domain_cohort[dom] != name:
                raise ValueError(f"cross-cohort registrable domain in {partition}")
            if px and px in proxy_cohort and proxy_cohort[px] != name:
                raise ValueError(f"cross-cohort family proxy in {partition}")
            family_cohort[fam] = name
            domain_cohort[dom] = name
            if px:
                proxy_cohort[px] = name

        result[name] = dict(root=mpath.parent, kind=kind, digest=digest, cases=cases)
    return result


def verify_zero_cross_partition_and_prior_overlap(
    partition_configs: dict[str, Path],
    prior_exclusions=None,
    seals: dict | None = None,
) -> dict:
    if set(partition_configs) != {"dev", "validation", "final"}:
        raise ValueError("all three partitions (dev, validation, final) required")

    seen_domains = {}
    seen_families = {}
    seen_proxies = {}
    seen_urls = {}
    seen_html = {}
    seen_refs = {}
    counts = {}

    for part in ("dev", "validation", "final"):
        cohorts = verify_v140_partition(partition_configs[part], part, seals=seals)
        part_pages = 0
        for cname, cohort in cohorts.items():
            root = cohort["root"]
            for c in cohort["cases"]:
                part_pages += 1
                dom = c["registrable_domain"]
                fam = c["publisher_family"]
                px = family_proxy(dom)
                raw_sha = c["sha256"]
                nu = normalized_url(c.get("url"))
                nfu = normalized_url(c.get("final_url"))

                if prior_exclusions is not None:
                    if dom in prior_exclusions.domains:
                        raise ValueError(f"prior exclusion overlap: domain in {part}/{cname}")
                    if px and px in prior_exclusions.families:
                        raise ValueError(f"prior exclusion overlap: family proxy in {part}/{cname}")
                    if raw_sha in prior_exclusions.html:
                        raise ValueError(f"prior exclusion overlap: raw html hash in {part}/{cname}")
                    if (nu and nu in prior_exclusions.urls) or (nfu and nfu in prior_exclusions.urls):
                        raise ValueError(f"prior exclusion overlap: url in {part}/{cname}")

                if dom in seen_domains and seen_domains[dom] != part:
                    raise ValueError(f"cross-partition domain overlap between {seen_domains[dom]} and {part}")
                if fam in seen_families and seen_families[fam] != part:
                    raise ValueError(f"cross-partition publisher family overlap between {seen_families[fam]} and {part}")
                if px and px in seen_proxies and seen_proxies[px] != part:
                    raise ValueError(f"cross-partition family proxy overlap between {seen_proxies[px]} and {part}")
                if raw_sha in seen_html:
                    raise ValueError(f"cross-partition raw html hash overlap in {part}")
                if nu and nu in seen_urls:
                    raise ValueError(f"cross-partition url overlap in {part}")

                seen_domains[dom] = part
                seen_families[fam] = part
                if px:
                    seen_proxies[px] = part
                seen_html[raw_sha] = part
                if nu:
                    seen_urls[nu] = part

                for d in c.get("documents", [c]):
                    txt = (root / d["gold"]).read_text(encoding="utf-8")
                    rd = ref_digest(txt)
                    if prior_exclusions is not None:
                        if rd in prior_exclusions.references or prior_exclusions.near_duplicate(sketch(txt)):
                            raise ValueError(f"prior exclusion overlap: reference text in {part}/{cname}")
                    if rd in seen_refs:
                        raise ValueError(f"cross-partition reference overlap in {part}")
                    seen_refs[rd] = part
        counts[part] = part_pages

    return dict(
        partitions=counts,
        total_pages=sum(counts.values()),
        total_domains=len(seen_domains),
        total_families=len(seen_families),
    )


def admit_v140_final_once(
    frozen: dict,
    cohorts: dict,
    root: Path,
    prior_admission_roots: tuple[Path, ...] = (),
) -> str:
    """One-shot final freeze admission guard; fails closed on any overlap or legacy marker."""
    ids = sorted(c["sha256"] for cohort in cohorts.values() for c in cohort["cases"])
    if not ids or len(ids) != len(set(ids)):
        raise ValueError("invalid final capture identity set")
    id_set = set(ids)
    identity = hashlib.sha256(("\n".join(ids)).encode("utf-8")).hexdigest()
    root.mkdir(mode=0o700, parents=True, exist_ok=True)

    with (root / "admission.lock").open("a+b") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        for check_root in (*prior_admission_roots, root):
            if not check_root.is_dir():
                continue
            for previous in sorted(check_root.glob("*.json")):
                marker = json.loads(previous.read_bytes())
                old_hashes = marker.get("source_capture_hashes")
                if not isinstance(old_hashes, list) or not old_hashes:
                    raise ValueError("existing final marker lacks overlap inventory")
                if id_set & set(old_hashes):
                    raise FileExistsError("overlapping final capture already admitted")
        with (root / f"{identity}.json").open("x", encoding="utf-8") as marker:
            json.dump(
                {**frozen, "source_capture_identity": identity, "source_capture_hashes": ids},
                marker,
                indent=2,
            )
            marker.flush()
            os.fsync(marker.fileno())
    return identity
