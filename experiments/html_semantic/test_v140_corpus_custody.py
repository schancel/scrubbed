from __future__ import annotations

import hashlib
import json
import pickle
import tempfile
import unittest
from pathlib import Path

from corpus_reserve import Exclusions
from v140_corpus_custody import (
    PRIOR_SEALS_PATH,
    SEALS_PATH,
    admit_v140_final_once,
    load_v140_seals,
    verify_v140_partition,
    verify_zero_cross_partition_and_prior_overlap,
)


def _sha(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def _write_cohort(root: Path, name: str, partition: str, kind: str, cases: list[dict]) -> dict:
    cdir = root / name
    cdir.mkdir(parents=True, exist_ok=True)
    rows = []
    for i, spec in enumerate(cases):
        hp = f"page-{i:03d}.html"
        gp = f"page-{i:03d}.txt"
        raw = spec["html"].encode("utf-8")
        gold = spec["gold"].encode("utf-8")
        (cdir / hp).write_bytes(raw)
        (cdir / gp).write_bytes(gold)
        row = dict(
            partition=partition,
            split="heldout" if partition == "final" else partition,
            url=spec["url"],
            final_url=spec["url"],
            registrable_domain=spec["domain"],
            publisher_family=spec["family"],
            path=hp,
            sha256=_sha(raw),
        )
        if kind == "mixed":
            row["discussion_scope"] = "complete-visible-capture"
            row["documents"] = [dict(type="discussion", gold=gp, reference_sha256=_sha(gold), replies=[{"text": spec["gold"]}])]
        else:
            row["gold"] = gp
            row["reference_sha256"] = _sha(gold)
        rows.append(row)
    mbytes = json.dumps(rows, sort_keys=True, separators=(",", ":")).encode("utf-8")
    mpath = cdir / "manifest.json"
    mpath.write_bytes(mbytes)
    return dict(name=name, kind=kind, manifest_sha256=_sha(mbytes), manifest=str(mpath))


class V140CorpusCustodyTests(unittest.TestCase):
    def test_public_seals_well_formed_and_disjoint_from_v130(self):
        seals = load_v140_seals()
        self.assertEqual(set(seals), {"dev", "validation", "final"})
        prior = json.loads(PRIOR_SEALS_PATH.read_bytes())
        prior_hashes = {v["sha256"] for part in prior.values() for v in part.values()}
        v140_hashes = []
        for part, cohorts in seals.items():
            self.assertTrue(cohorts, f"empty partition {part}")
            for name, meta in cohorts.items():
                h = meta["sha256"]
                self.assertEqual(len(h), 64)
                self.assertNotIn(h, prior_hashes)
                v140_hashes.append(h)
        self.assertEqual(len(v140_hashes), len(set(v140_hashes)))
        raw_text = SEALS_PATH.read_text(encoding="utf-8")
        self.assertNotIn("http://", raw_text)
        self.assertNotIn("https://", raw_text)
        self.assertNotIn("/Users/", raw_text)

    def test_cross_partition_and_prior_overlap_rejected(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            c_dev = _write_cohort(root, "editorial-dev", "dev", "editorial", [
                dict(url="https://alpha-news.org/1", domain="alpha-news.org", family="alpha",
                     html="<html><body>Alpha story one</body></html>", gold="Alpha story one body"),
            ])
            c_val = _write_cohort(root, "editorial-validation", "validation", "editorial", [
                dict(url="https://beta-news.org/1", domain="beta-news.org", family="beta",
                     html="<html><body>Beta story one</body></html>", gold="Beta story one body"),
            ])
            c_fin = _write_cohort(root, "editorial-final", "final", "editorial", [
                dict(url="https://gamma-news.org/1", domain="gamma-news.org", family="gamma",
                     html="<html><body>Gamma story one</body></html>", gold="Gamma story one body"),
            ])
            cfgs = {}
            seals = {}
            for part, item in (("dev", c_dev), ("validation", c_val), ("final", c_fin)):
                p = root / f"cohorts-{part}.json"
                p.write_text(json.dumps([item]), encoding="utf-8")
                cfgs[part] = p
                seals[part] = {item["name"]: {"kind": item["kind"], "sha256": item["manifest_sha256"]}}

            # Clean disjoint case passes
            res = verify_zero_cross_partition_and_prior_overlap(cfgs, seals=seals)
            self.assertEqual(res["total_pages"], 3)

            # Prior exclusion overlap fails closed
            ex = Exclusions()
            ex.add_identity("gamma-news.org", None, None)
            with self.assertRaisesRegex(ValueError, "prior exclusion overlap"):
                verify_zero_cross_partition_and_prior_overlap(cfgs, prior_exclusions=ex, seals=seals)

            # Cross-partition family proxy overlap fails closed
            c_bad = _write_cohort(root, "editorial-final-bad", "final", "editorial", [
                dict(url="https://alpha-news.net/2", domain="alpha-news.net", family="alpha2",
                     html="<html><body>Different bytes</body></html>", gold="Different gold text"),
            ])
            p_bad = root / "cohorts-final-bad.json"
            p_bad.write_text(json.dumps([c_bad]), encoding="utf-8")
            bad_cfgs = {**cfgs, "final": p_bad}
            bad_seals = {**seals, "final": {c_bad["name"]: {"kind": c_bad["kind"], "sha256": c_bad["manifest_sha256"]}}}
            with self.assertRaisesRegex(ValueError, "cross-partition"):
                verify_zero_cross_partition_and_prior_overlap(bad_cfgs, seals=bad_seals)

    def test_one_shot_final_marker_guard(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            v140_adm = root / "v140-admissions"
            prior_adm = root / "prior-admissions"
            prior_adm.mkdir()
            (prior_adm / "prev.json").write_text(json.dumps({
                "source_capture_identity": "prev",
                "source_capture_hashes": ["priorhash1"],
            }))

            # Overlapping with prior consumed final fails closed
            with self.assertRaises(FileExistsError):
                admit_v140_final_once(
                    {"input_seals": ["s0"]},
                    {"c": {"cases": [{"sha256": "priorhash1"}]}},
                    v140_adm,
                    prior_admission_roots=(prior_adm,),
                )

            # Fresh final admits once
            cohorts = {"c": {"cases": [{"sha256": "fresh1"}, {"sha256": "fresh2"}]}}
            admit_v140_final_once({"input_seals": ["s1"]}, cohorts, v140_adm, prior_admission_roots=(prior_adm,))
            self.assertEqual(len(list(v140_adm.glob("*.json"))), 1)

            # Re-admission of same or subset fails closed
            with self.assertRaises(FileExistsError):
                admit_v140_final_once({"input_seals": ["s2"]}, {"c": {"cases": [{"sha256": "fresh2"}]}}, v140_adm)

            # Legacy marker without source_capture_hashes fails closed
            legacy_root = root / "legacy"
            legacy_root.mkdir()
            (legacy_root / "old.json").write_text('{"source_capture_identity":"old"}')
            with self.assertRaises(ValueError):
                admit_v140_final_once({"input_seals": ["s3"]}, cohorts, legacy_root)

    def test_private_v140_corpus_if_present_matches_seals_and_zero_overlap(self):
        priv = Path.home() / "Library/Caches/scrubd-v140-private"
        ex_path = priv / "exclusions_v130.pkl"
        if not ex_path.is_file():
            self.skipTest("private v1.4.0 reserve not present on this host")
        ex = pickle.loads(ex_path.read_bytes())
        cfgs = {part: priv / f"cohorts-{part}.json" for part in ("dev", "validation", "final")}
        for part, cfg in cfgs.items():
            verify_v140_partition(cfg, part)
        summary = verify_zero_cross_partition_and_prior_overlap(cfgs, prior_exclusions=ex)
        self.assertEqual(summary["total_pages"], 117)
        self.assertEqual(summary["partitions"]["dev"], 36)
        self.assertEqual(summary["partitions"]["validation"], 37)
        self.assertEqual(summary["partitions"]["final"], 44)


if __name__ == "__main__":
    unittest.main()
