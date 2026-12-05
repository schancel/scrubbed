# Parser-backed frozen template profiles — development experiment (#659)

**Decision: reject profile-assisted removal as an extraction policy for now.**
Retain this opt-in evaluator and immutable profile format as evidence, not a
runtime dependency. On the matched development cohorts, structural recurrence
plus independent chrome context never increases proxy chrome removal over
independent context alone. Larger profiles recover some conservative abstentions
of smaller profiles but do not earn their own complexity. Recurrence-only removal
would remove hundreds of reference-overlapping blocks. Do not change the existing
selector or production defaults.

Base parser/selector: Scrubbed `9781f210c10af8adc7ce6fde159676425d81dae3`.
This slice extends the prior authored Stage 0 evaluation (#244) and lxml
leaf-recurrence proxy (#632); neither prior result measured the native parser
adapter. It does **not** measure article output F1 or claim semantic block labels
from whole-document references. The native probe inventories direct element
children of an already-selected DOM root, including candidates the existing
selector's rendering may already suppress; its classification is a hypothetical
refinement, not an extraction mutation.

## Contract and bounds

- Actual Lexbor `parseHtml` and `extractMainContent(..., false)`, plus the existing
  `domain.template_profiles.BlockTree`, `directElementChildren` and
  `blockSignalsAt` seam. No `data-*` fixture signals are accepted. Input is at
  most 1 MiB; existing native parser caps apply; this experimental domain mirror
  admits at most 8,192 nodes, 256 direct element children, 256 KiB aggregate text
  and 1,024-byte structural signature. Missing/non-DOM selection or exceeded cap
  falls back with no profile removal. Independent chrome cues use explicit tags
  and exact English class/id/role tokens; no language-general claim.
- Origin is normalized scheme/hostname/port, not publisher identity. Family is
  a versioned, coarse stable first URL path component (dynamic fallback), and
  layout revision is the selected node's ancestor-tag chain. Hash all three
  into scope identity. Different scope/layout abstains. Changes within a same
  ancestor chain are only detected by signature recurrence, a conservative but
  incomplete layout-drift guard; no publisher aliases or visual layout inference.
- Select independent training pages by SHA-bound URL and exact content digest,
  with distinct paths enforced again at freeze. A signature votes at most once
  per page; variation is the count of distinct page-level sets of normalized-text
  hashes and cannot exceed page votes. Exact two-document baseline hashes
  normalized text (retains order) within each structural fingerprint; these
  exact hashes remain private ephemeral training state, never persisted.
- `parser-template-profile:v2` / `lexbor-selected-direct-children:v1`: sorted
  canonical JSON, bounded 4,096 structural digest keys, 512 KiB/profile, 1,024
  files/directory; version/options/thresholds/veto, distinct source training
  identity/content and path digest, provenance restriction, evidence counts,
  evidence SHA and whole-record SHA identity. Output bytes are validated against
  strict schema/options, count bounds and digests. Optional private directory
  uses create-only digest paths; replays verify byte equality. Structural
  classification is identical from verified profile bytes without training docs
  or exact-text hashes. No network/fetch, mutable online learning or DB.
- Removal is **hypothetical** and requires structural recurrence >=0.66,
  explicit independent chrome cue and score >=3 (chrome role 2, edge/low direct
  text/high link each 1; page-level variation >=0.66 subtracts 1), and no
  preservation veto. Protect structured descendants (tables, lists, quotes,
  captions, headings, code, article) and non-link-heavy >=25-token prose.
  Text length is a conservative multilingual token proxy, not universal
  semantics. No recurrence-only removal. Compare independent context alone,
  exact-two with context, and structural context for five sample sizes.

## Authored fail-before / pass-after

28 generated, redistribution-safe HTML fixtures without data-* annotations:
25 pages of one source/family and 3 distinct-domain unknown pages. Freeze 20,
score 5 held-out source pages; truth markers independently designate substantive
prose, heading, quotation, recurring civic table and mislabelled substantive
article series versus explicit account/recommendation/footer chrome. Early v1
scoring failed the new mislabeled `class=related` series regression, marking
5/30 content blocks for removal (and 15/15 chrome); 16.7% content loss. The v2
substantive-nonlink guard retains all 30/30, and still identifies 15/15 chrome
at every size (independent context also does so). Two-document exact-text
recurrence finds only 10/15 chrome because recommendations vary. The invalid
recurrence-only counterfactual marks all 30 content blocks at every size.
Unknown-domain fallback retains all 18 content and 9 chrome blocks. Regression
checks include layout drift, training-page replay, duplicate identity/content,
reversed profile identity, label poisoning, corrupt profile rejection and frozen
bytes replay. These fixtures are chosen to exercise invariants, not accuracy
estimates.

## Development-only evaluation

Five existing `dev.json` manifests, previously observed development data:
`optimization-split-v1`, `optimization-arabic-v1`,
`optimization-chinese-v1`, `optimization-multilingual-v1`, and
`optimization-russian-v1`. Only article-labelled rows, existing local files,
exact content-hash checks and URL/content dedup. No final/new reserve, validation
or historical holdout manifest read. SHA-256 manifest identities (sorted):

```
3a8547614163528372396ddfad7e84f31357b5845a4c0207fa72d2a1e64be165
51fdbfda281df32a811d1133ca5105b8725c232d68bebc11009827e474922df4
8381f91e1131ff8e4581f9685e370deebfac0dc6654e56340841512b7facb2ee
b6b32a1d688337241bc38f9a2e223c53498a37264f5d5c1e3c5df74edc27f79f
c2ce88bfa6915bfa2da5d4d24bfef16d84881e520973acbcee2362742936b43c
```

SHA-derived registrable-domain partition reserves entire domains (hash modulo
5) for unknown-family fallback within development. For each exact scope sort
by stable URL digest, hold out the last max(1,floor(n/5)) pages, train first
k remaining pages. Cap each pre-parse origin/path-family group at 30 pages
without consulting quality. This is not chronological acquisition; heldout means
not trained on, not known later-in-time. Near-duplicate/reprint detection beyond
exact digest/path is not guaranteed; no final generalization claim. The common
20-sample cohort is scored for all five sample sizes to avoid comparing different
families across k.

3,581 distinct eligible rows before pre-scope cap; 2,734 selected for probe
(12 oversized raw excluded before admission); 2,526 had usable selected child
inventory, 46 selector abstain/non-DOM, 158 child cap/empty, 4 tree cap. Of
selected pages, 411 in 110 domain-disjoint unknown domains and the remaining
2,115 in 571 other domains. 568 scopes had fewer than three usable pages; 111
scopes had 271 held-out pages, with k-dependent distinct training availability.
Untrained/unknown scopes perform no profile removals. Whole-reference token
multiset overlap >=90% is *proxy content*, <=10% proxy chrome, otherwise
ambiguous (fewer than 4 tokens or empty reference ambiguous). These are not
human block labels, nor output precision/recall. Count ambiguous separately.

| k | Frozen profiles | Held-out pages | Proxy content / chrome / ambiguous blocks | Independent context removed C/Ch/A | Structural + context removed C/Ch/A | Recurrence-only diagnostic C/Ch/A |
|---:|---:|---:|---:|---:|---:|---:|
| 2 | 102 | 236 | 1772 / 59 / 322 | 0 / 7 / 1 | 0 / 0 / 0 | 1278 / 52 / 226 |
| 3 | 95 | 229 | 1727 / 50 / 305 | 0 / 7 / 1 | 0 / 2 / 1 | 1457 / 45 / 221 |
| 5 | 78 | 212 | 1532 / 46 / 271 | 0 / 7 / 1 | 0 / 5 / 0 | 1208 / 39 / 193 |
| 10 | 36 | 155 | 1252 / 31 / 239 | 0 / 7 / 1 | 0 / 7 / 1 | 1025 / 28 / 177 |
| 20 | 21 | 111 | 848 / 23 / 128 | 0 / 5 / 0 | 0 / 5 / 0 | 692 / 20 / 71 |

Keep-all baseline removes zero. Exact two + context removes zero across 236
held-out pages (misses all 59 proxy chrome). Structural + context removes 0,
2, 5, 7, 5 known-proxy chrome at k=2/3/5/10/20 respectively without removing
known-proxy content; denominator differs by k. On identical common k20 cohort
(848/23/128), independent context always identifies five proxy chrome and
structural+context identifies 0/0/5/5/5; no content/ambiguous removals. Thus larger
profiles improve on the restrictive two/three-page variants, but do **not**
improve on independent context. The 20-page profile's proxy chrome recall is
5/23 = 21.7%, not sufficient whole-page removal; it is not a F1 gain.

The 20-page profile language slices (content/chrome/ambiguous) are Arabic
463/21/50, Persian 14/0/22, Somali 28/0/0, Urdu 112/0/46 and Chinese 231/2/10.
All five identified chrome blocks are Arabic; no lower-bound evidence of
improvement in Chinese or other language slices. Unknown-domain fallback:
5,796/148/1,418 blocks across 411 pages, **zero removals**. Candidate scope
availability is skewed; 21 families are not enough for general population claims.

Final profile set identity `f8742be69b3612cb6d3b658506365c4aeb8abfb65605e70c25b3d26ce2684119`.
332 canonical private profiles, largest 7,389 bytes; aggregate directory ~1.4 MiB
on local FS. Whole offline Python + native batch invocation 13.36 s wall,
63,356,928 B maximum RSS reported by macOS `/usr/bin/time -l`; not native runtime
p95, allocator performance, or production per-page cost. Replaying into the same
private profile directory validated exact canonical bytes without overwriting.
Final aggregate JSON SHA256 `7bd51f7a5c668d8a4e94f2c0b38349eeafbc07abae72f4c73cbb64fa4014616c`.
Only aggregate results are reported; no source/reference text, URLs, domain
names, learned per-text hashes, or private artifact files committed.

## Reproduce and gates

Build Lexbor using existing repo `dub build` or existing exact compatible native
archive; example for this local experiment:

```sh
ldc2 -i -O3 -release -Isource experiments/template_profiles/parser_probe.d \
  .dub/lexbor/liblexbor_static.a -of=/tmp/scrubd-template-parser-probe
python3 experiments/template_profiles/parser_evaluation.py --probe /tmp/scrubd-template-parser-probe
P="$HOME/Library/Caches/scrubd-bench"
D=$(mktemp -d)
python3 experiments/template_profiles/parser_evaluation.py \
  --probe /tmp/scrubd-template-parser-probe --profile-dir "$D" \
  --manifest "$P/optimization-split-v1/dev.json" \
  --manifest "$P/optimization-multilingual-v1/dev.json" \
  --manifest "$P/optimization-arabic-v1/dev.json" \
  --manifest "$P/optimization-chinese-v1/dev.json" \
  --manifest "$P/optimization-russian-v1/dev.json"
```

`parser_probe` is a private IPC adapter, do not invoke `--private-pipe` into a
public terminal/log with private input. The evaluator consumes the pipe in
memory, discards text after computing aggregate overlap and hashes, and refuses
non-development manifest rows. Existing authored `check.d` and `domain_check.d`
both pass (15 prior pages, 75 spans, 25 heldout decisions byte-identical). New
native probe build, authored fixtures, canonical profile replay including byte
validation, private dev batch and Python syntax gate pass. No production module,
public default, user data or online model changed. No final reserve accessed.

## Follow-through

Keep the existing default. Do not add a persisted profile/runtime API or make
Chrome decisions depend on this weak evidence until a genuinely independent
human block corpus shows a material advantage over contextual rules. For other
lanes the frozen scope and count schema can serve as an optional offline ablation,
but no learned rule is promoted. The current negative result narrows the next
high-value hypothesis toward ownership/context rather than multi-page state.
