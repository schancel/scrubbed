from pathlib import Path
import json
from tempfile import TemporaryDirectory
import unittest

from corpus_manifest import labeled, make_view, sha, freeze, SOURCE_DIRS
from corpus_reserve import Exclusions, admit, restricted_source, sketch, similarity
from corpus_verify import verify


class CorpusProtocolTests(unittest.TestCase):
    def test_primary_labels_are_not_negative_presence(self):
        primary, presence, basis = labeled({"dataset":"WCXB","style":"forum"})
        self.assertEqual(primary,"forum")
        self.assertIs(presence["discussion"],True)
        self.assertIsNone(presence["article"])
        primary, presence, basis = labeled({"dataset":"WebMainBench","style":"Conversational"})
        self.assertIsNone(primary)
        self.assertTrue(all(x is None for x in presence.values()))
        primary, presence, basis = labeled({"dataset":"ISPRAS-multilingual","style":"Article"})
        self.assertEqual(primary,"article")
        self.assertIs(presence["article"],True)
        self.assertIsNone(presence["discussion"])

    def test_view_rejects_nondev_and_excludes_unknown_domain(self):
        with TemporaryDirectory() as t:
            root=Path(t); p=root/"manifest.json"
            (root/"a.html").write_text("fixture")
            (root/"a.txt").write_text("gold")
            row=dict(path="a.html",gold="a.txt",sha256=sha(b"fixture"),split="heldout")
            p.write_text(json.dumps([row]))
            with self.assertRaisesRegex(ValueError,"unexpected source split"):
                make_view([p],"dev")
            row["split"]="dev"; p.write_text(json.dumps([row]))
            rows, _, excluded=make_view([p],"dev")
            self.assertEqual((rows,excluded),([],1))

    def test_view_rejects_mutated_source_bytes(self):
        with TemporaryDirectory() as t:
            root=Path(t)
            (root/"fixture.html").write_text("original")
            (root/"gold.txt").write_text("reference")
            row=dict(path="fixture.html",gold="gold.txt",sha256=sha(b"original"),
                     split="dev",registrable_domain="example.org")
            m=root/"dev.json";m.write_text(json.dumps([row]))
            self.assertEqual(len(make_view([m],"dev")[0]),1)
            (root/"fixture.html").write_text("changed")
            with self.assertRaisesRegex(ValueError,"source HTML hash mismatch"):
                make_view([m],"dev")

    def test_frozen_views_disjoint_and_reproducible(self):
        with TemporaryDirectory() as t:
            root=Path(t); cache=root/"cache"; cache.mkdir(); daniel=root/"daniel"
            sources=[cache/d for d in SOURCE_DIRS]+[daniel]
            for i,p in enumerate(sources):
                p.mkdir()
                for part in ("dev","validation"):
                    (p/f"{part}.html").write_text(f"fixture-{i}-{part}")
                    (p/f"{part}.txt").write_text("gold")
                    row=dict(path=f"{part}.html",gold=f"{part}.txt",
                             sha256=sha((p/f"{part}.html").read_bytes()),
                             split="dev" if part=="dev" else "heldout",
                             registrable_domain=f"{part}-{i}.org",
                             dataset="WCXB",style="article")
                    (p/f"{part}.json").write_text(json.dumps([row]))
            a,b=root/"a",root/"b"
            ra,rb=freeze(cache,daniel,a),freeze(cache,daniel,b)
            self.assertEqual(ra,rb)
            self.assertEqual((a/"dev.json").read_bytes(),(b/"dev.json").read_bytes())
            with self.assertRaises(FileExistsError):
                freeze(cache,daniel,a)
            m=sources[-1]/"validation.json"
            r=json.loads(m.read_text()); r[0]["registrable_domain"]="dev-0.org"
            m.write_text(json.dumps(r))
            with self.assertRaisesRegex(ValueError,"cross-partition"):
                freeze(cache,daniel,root/"bad")

    def test_reference_duplicate_sketch(self):
        text=" ".join(f"word{i}" for i in range(500))
        same=text.replace("word250","changed")
        distinct=" ".join(f"other{i}" for i in range(500))
        self.assertGreaterEqual(similarity(sketch(text),sketch(same)),.8)
        self.assertEqual(similarity(sketch(text),sketch(distinct)),0)
        ex=Exclusions(); ex.add_reference(text)
        self.assertTrue(ex.near_duplicate(sketch(same)))
        self.assertFalse(ex.near_duplicate(sketch(distinct)))
        self.assertFalse(ex.near_duplicate(sketch("few words")))

    def test_short_near_duplicate_with_nine_shared_shingles(self):
        original=" ".join(f"word{i}" for i in range(14))
        changed=original.replace("word0","replacement")
        a,b=sketch(original),sketch(changed)
        self.assertEqual((len(a),len(b),len(a&b)),(10,10,9))
        self.assertAlmostEqual(similarity(a,b),9/11)
        ex=Exclusions(); ex.add_reference(original)
        self.assertTrue(ex.near_duplicate(b))

    def test_restricted_explicit_only(self):
        self.assertTrue(restricted_source(b'{"isAccessibleForFree":false}'))
        self.assertTrue(restricted_source(b'{"isAccessibleForFree":"false"}'))
        self.assertFalse(restricted_source(b'{"isAccessibleForFree":true}'))
        self.assertFalse(restricted_source(b'<p>The council debated a paywall.</p>'))

    def test_reserve_rejects_prior_domain_family_hash_gold_and_near(self):
        from corpus_manifest import sha
        with TemporaryDirectory() as t:
            root=Path(t); ex=Exclusions()
            ex.add_identity("historic.example.com","https://old.example.com/a",sha(b"old raw"))
            # eTLD+1 values, not individual hosts
            ex.add_identity("historic.com",None,None)
            text=" ".join(f"word{i}" for i in range(200))
            ex.add_reference(text)
            def row(url, body, gold, host=None):
                return dict(dataset="synthetic",page_type="article",url=url,host=host),body,gold
            data=[
                row("https://historic.com/a",b"A","Domain duplicate"),
                row("https://historic.net/a",b"B","Family duplicate"),
                row("https://new-site.org/a",b"old raw","Hash duplicate"),
                row("https://new-site.org/b",b"C",text.upper()),
                row("https://new-site.org/c",b"D",text.replace("word50","replacement")),
                row(None,b"E","unknown origin"),
                row("https://new-site.org/d",b'{"isAccessibleForFree":false}',"Restricted"),
                row("https://fresh-site.org/a",b"F","Fresh reference"),
                row(None,b"G","Another distinct reference",host="different.org"),
            ]
            rows,rejected=admit(ex,data,root)
            self.assertEqual(len(rows),2)
            self.assertEqual(sum(rejected.values()),7)
            self.assertEqual(rejected["synthetic:near-reference-duplicate"],1)
            self.assertEqual(rejected["synthetic:historical-domain-label-alias"],1)
            self.assertEqual(rejected["synthetic:explicit-restricted-access"],1)
            self.assertTrue(all(r["partition"]=="final" and r["split"]=="heldout" for r in rows))
            self.assertNotIn("Fresh reference",json.dumps(rows))
            self.assertIsNone(rows[1]["url"])

    def test_sealed_manifest_verifies_both_byte_identities(self):
        with TemporaryDirectory() as t:
            root=Path(t)
            (root/"x.html").write_bytes(b"fixture")
            (root/"x.txt").write_bytes(b"reference")
            row=dict(partition="final",split="heldout",path="x.html",gold="x.txt",
                     sha256=sha(b"fixture"),reference_sha256=sha(b"reference"),
                     registrable_domain="example.org")
            m=root/"manifest.json";m.write_text(json.dumps([row]))
            ident=sha(m.read_bytes())
            self.assertTrue(verify(m,ident)["verified_source_bytes"])
            (root/"x.txt").write_text("changed")
            with self.assertRaisesRegex(ValueError,"reference hash mismatch"):
                verify(m,ident)
            with self.assertRaisesRegex(ValueError,"manifest hash mismatch"):
                verify(m,"0"*64)
            (root/"x.html").write_text("changed")
            with self.assertRaisesRegex(ValueError,"HTML hash mismatch"):
                verify(m,ident)

if __name__=="__main__":
    unittest.main()
