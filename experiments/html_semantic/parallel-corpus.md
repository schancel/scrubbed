# Parallel extraction quality: new independent corpus protocol

This report contains aggregate-only identities and metrics. The independent
corpus worker did not implement extraction rules and did not expose final or
blind validation record identity, HTML, reply bodies or individual prediction
output to candidate workers. The previous #669 final remains consumed; it was
used only as historical deduplication evidence, not an evaluation reserve.

## Fresh source cohorts

The new private snapshots were collected from ordinary public HTML responses,
after checking public robots rules and source terms/licensing where available.
A `403`, `429`, login, challenge, denied path, automated-access prohibition,
unclear ownership, incomplete visible thread, or over-limit capture was not
admitted. No access-control circumvention was used. A robots `404` is an absent
policy, not a positive grant; the official source's public-domain or open-data
terms and ordinary public access were checked separately. Original source
rights remain with their publishers and contributors. This is private local
extraction quality measurement, not permission for a downstream commercial
republishing, model-training, public corpus or user-content use.

| Cohort | Partition | Unique captures | Independent families | Scope |
|---|---|---:|---:|---|
| Complete forum snapshots | dev | 8 | 2 | 40 visible reply/post owners |
| Conventional forum supplement | dev | 5 | 1 | 19 visible post owners |
| Alternate conventional forum supplement | dev | 4 | 1 | 13 visible post owners, only literal dates |
| Source-backed editorial structure | dev | 13 | 2 | 5 tables, 205 source anchor cells, 5 span anchors |
| Multilingual articles | dev | 18 | 2 | Arabic 6, Persian 12 |
| Complete forum snapshots | validation | 13 | 3 | 43 visible reply/post owners |
| Source-backed editorial structure | validation | 4 | 1 | 4 tables, 379 source anchors, 3 span anchors |
| Multilingual/local articles | validation | 18 | 2 | Russian 3, English local African 15 |
| Complete forum snapshots | final | 10 | 2 | 40 visible reply/post owners |
| Editorial statistical article | final | 1 | 1 | source-owned article paragraphs and metadata |
| Table-rich statistical releases | final | 4 | 1 | 35 visible tables, 8,341 source anchor cells, 221 span anchors |
| Multilingual articles | final | 31 | 1 | Arabic 8, Persian 4, Russian 10, Chinese 9 |

Final total 46 captures across five families; editorial 36/3 families, forum
10/2 families. The multilingual final alone is one archival publisher family;
its per-language measurements are not cross-publisher generalization proof.
The table-rich final is intentionally classified `statistical-release`, not
ordinary news article. It exercises real complex table markup and content
order; report the classification separately. The independent validation
supplied six families across its editorial and discussion captures; domain-
cluster uncertainty can be wide or degenerate on these small families.

Fresh and historical captures were screened by explicit partition grouping
publisher family/domain, registrable domain label alias proxy, normalized URL,
HTML/reference digest, and conservative bottom-128 five-token near-reference
sketch similarity >=.80. Historical inventory (including admitted and original
previous article datasets and both consumed finals) contained 8,322 domains,
7,700 alias keys, 19,829 normalized URLs, 23,274 raw/newline-normalized HTML
hashes, 21,432 reference hashes, 21,353 sketches. Joint audit of the current
cohorts checked all source/reference bytes and rejected zero admitted cross-
partition collisions. A domain-label proxy does not establish corporate
ownership. Multilingual translations may evade lexical near-reference sketches;
their publisher family remains grouped together.

## Source-backed labels and limitations

Forum snapshots use explicit source DOM post owners, associated body, author,
posting-time fields and direct parent declaration where present. Listing post
counts reconciled every admitted snapshot, and terminal page navigation did
not expose additional hidden/paginated posts. A complete visible capture says
nothing about deleted, dynamic-only, inaccessible or later posts. Quoted reply
content is retained as visible authored body; quotation alone does not establish
thread parent. Root known-null and explicit resolved earlier parent are scored;
other ancestry remains unknown. Machine-readable dates are scored only where
explicit source evidence exists. Literal dates may be retained privately without
invented normalized values. Public forum snapshots containing anonymous
session markup, user handles, quotes and other source text remain private.

A source-only authority audit found a small divergence between an explicitly
local first-post timestamp and the containing topic's datePublished. The owner-
local posting timestamp is more specific. This corrected one dev label and
 two final labels before any extraction of final cases. The old dev and final
seals are retired; source HTML/reference bytes were unchanged. Validation
labels did not change. Multilingual final provenance likewise corrected the
source license URL only (identical source/reference bytes and editorial gold),
before final admission. See current seals below.

Editorial structure gold is an independent audit of explicit source-owned
article bodies, headings, lists, quotes, image references, captions and table
cell origins. Static semantic-hidden controls, navigation, explicit non-content
wrappers and closed hidden cells are excluded rather than labelled lost text.
Table coordinates are zero-based row/column origins with original declared
rowspan/colspan; repeated occupied positions are not separate gold cells.
An evaluator may exclude empty anchors from exact meaningful-cell metrics;
report the corresponding denominator rather than raw physical anchor count.
No GFM table can recover original span semantics perfectly, so actual aligned
cell origins, dimensions, correspondence and ordered text are distinct metrics.
A legacy rendered count overlap does not prove region/table correspondence.
Metadata labels name explicit unique source evidence, not inferred dates,
authors or publisher/site equivalence; normalized dates are compared only for
supported explicit Gregorian shapes. Fresh article body-owner labels may
include visible in-body license notices; report this as a small known limitation
rather than interpret notice removal as evidence of editorial fidelity gain.

A separate source-only publisher and declared-language supplement labels unique
typed Article-owned publisher entity or explicit same @id typed organization/
person name and actual declared HTML language. It reuses the existing dev/val
source captures solely for field scoring; it is not a new article cohort or
new holdout. Unknown or conflicting roles are not negatives. No final metadata
labels were added after candidate results became available.

## Current manifest seals

| Cohort | SHA-256 of exact manifest bytes |
|---|---|
| forum dev, corrected | `6c13a13917cc32efa25e2070e9cb1895173bed3634b230d1d1131819857ccd41` |
| conventional forum dev | `e00074c2327ae7c105753abc1074b82235aab36f7244158c8f6596fdae6fec00` |
| alternate conventional forum dev | `0a6f650db0bddb1f667ff3df22b9b85c2ded096fd2949360ddcc98f752142fc6` |
| structure dev | `8c4a9629116ed39778d2055ec346b010e6f262f1741d08feea73cd4bb916a25d` |
| multilingual dev | `9119c5e2c7466cc7fd42e22680c685632343e58fdb10820c0a01bd61c9baedfa` |
| forum validation | `a3f42c864b55142d63195a7890c366a64ef8fe5740c639b591277ebabbf2f93e` |
| structure validation | `dc31987e87e012f290ee91ad5b1501737de170388f058c6d041f87dc683f5ed4` |
| multilingual validation | `66c983b50a5d3e2976190e7d6cde98809333298055f4bc9501418e5421062b5c` |
| forum final, authority corrected | `a512e48dd8106332a4a3362b2090b297a5c1467b6c2f3e266df6896c27ba92ea` |
| structure/article final | `15f9231201d48bcc83f92df96d572dc63491d4e99939b08089f91e9ba40020df` |
| final statistical release supplement | `9fc407c532fe0318d41d3d8c48787a44ae6479ff0b2c984d3c87c95e5b4a3afb` |
| multilingual final, provenance corrected | `a3c30924d8eeccd50b27fa3f077ed71b60b23a3f80ff8a7bc47bc3a416b4633d` |

Old forum-final seal `92008d29d468a822649d9b1b259db62b3ce9451af88e419e15513b02a60690d5`
and old multilingual provenance seal
`c43207f38c74866ff6c58ed230435ec8191d84837be9712d663e423bc1cc8cf5`
are retired before any final admission. The executable coordinator gate pins
only the exact current four final seals, requires a complete and reviewed
immutable Git commit/option plan, builds candidates from Git archives, runs
all routes/options and aggregate/paired evaluator APIs on redistributable
synthetic HTML first, re-verifies source/reference bytes and seals after builds,
uses an exclusive canonical user-owned admission ledger keyed by sorted seal
set, and rechecks every native batch's source/gold hashes. No same-seal final
second admission, no record-level stdout in repository/logs, no final tuning.
This is operator enforcement against mistakes, not tamper-proof against a
malicious local filesystem owner.

## Retention and reproducibility

Private source directories are mode 0700, files 0600. Private provenance has
original URL, capture time, source terms and robots hashes, source HTML and
reference hashes, owner/body source paths, independent annotation decisions
and selection/rejection records. To fulfill withdrawal/delete, identify by URL
or digest in private manifests, quarantine the consumed or sealed cohort,
remove all private raw captures, copied corpus bytes, per-case derived records
and any source export holding the deleted row; revoke affected seal and
prevent re-admission. Aggregate reports do not carry source text or record
identities. Rights/reproduction restrictions may require deletion even while
aggregate evidence remains. The corpus builder/source-only annotation scripts
and capture configurations live privately alongside manifests; public code
includes generic evaluators, reproducible authored tests, exact probe and
integrity/admission workflow. No private source capture or final identity
beyond manifest seals and aggregate family/language counts is committed.
