# Parallel quality convergence: fresh multilingual article corpus

This document is aggregate-only. No source article text, private capture
identifier, per-case URL, or final case-specific annotation is committed.
The corpus worker did not design or evaluate an extractor. All new source
captures were selected by public source index and preassigned publisher
families, not by candidate behavior.

## Source admission and families

Historical domain/family aliases, URL, raw and normalized HTML SHA-256,
normalized reference SHA-256, and conservative bottom-128 5-token shingles
(Jaccard >= 0.80 as in the prior reserve protocol) were screened against the
joint private history inventory. The historical final cohorts were used only
for duplicate screening, never to tune or evaluate an extractor. Within and
between splits, exact/near-reference duplicate and URL/HTML duplicate tests
also apply. Known publisher families are assigned to one partition; no
subdomain/language-edition split across a family is allowed.

Fresh, bounded, ordinary public HTML GETs were made with a named research
user-agent, a one-second host-specific pause, a maximum 1 MiB retained capture,
and per-host robots checks. No login, paywall, captcha, third-party media
download, or access-control bypass. The publisher's own text-use policy and
article-specific footer were checked. Private capture inventories retain
original/final URLs, timestamp, original HTML, and robots/terms evidence;
private manifests retain exact source/reference hashes, explicit text rights,
and source owner paths for deletion. Public reports expose only aggregates.

Publisher policies for the admitted sources:

- SciDev.Net [Arabic policy](https://www.scidev.net/mena/content/policies.html):
  written source text CC BY 2.0 except specifically reserved content.
- Mehr News Agency Persian original edition: publisher's explicit English CC
  BY 4.0 text notice in each admitted article footer. The Arabic edition had
  a conflicting all-rights-reserved footer and was **not** admitted.
- GroundUp [license-change notice](https://groundup.org.za/licence-change/):
  only older articles explicitly carrying CC BY-ND 4.0 in their own
  article-copyright block were admitted. The post-April-2026 permission-based
  license was not used. Southern African local-news articles in English
  are geography coverage, not evidence of African-language coverage.
- Meduza [publisher policy](https://meduza.io/pages/contacts/): only
  explicitly source-marked CC BY text coverage, not third-party images or
  wire material. One selected URL failed HTTP and was not admitted.
- Wikimedia Wikinews: each admitted article's own linked copyright-footer
  text license was retained (Arabic/Persian BY-SA 4.0, other editions BY
  2.5/4.0 as applicable). All editions are **one publisher family**. No
  non-main-namespace satire or help pages, source lists, or administrative
  pages are intended as editorial gold.

Excluded or not admitted: publisher explicitly forbidden or conflicting
rights, publishers from the historical family inventory (including Global
Voices and the VOA family), blocked robots/HTTP paths, non-main Wiki
namespace, and undersized or ambiguous source-owner annotation. Other
possible African-language sources did not deliver eligible independently
labeled HTML in this bounded acquisition. This is not general coverage
of all local languages.

## Cohorts sealed before candidate selection

| Partition | Articles | Languages | Registrable domains / publisher families |
|---|---:|---|---|
| Development | 18 | Arabic 6, Persian 12 | 2/2 |
| Validation (blinded) | 18 | Russian 3, Southern African local English 15 | 2/2 |
| Fresh final (not opened) | 31 | Arabic 8, Persian 4, Russian 10, Chinese 9 | 1/1 |

None of the admitted 67 records failed the prior exact/near duplicate or
domain-family screen. Four retained source captures were excluded at
annotation (3 insufficient source-owned body, 1 non-main-namespace). These
counts are source admission/annotation counts, not extractor success.

Seals:

- Dev `9119c5e2c7466cc7fd42e22680c685632343e58fdb10820c0a01bd61c9baedfa`
- Validation `66c983b50a5d3e2976190e7d6cde98809333298055f4bc9501418e5421062b5c`
- Final `a3c30924d8eeccd50b27fa3f077ed71b60b23a3f80ff8a7bc47bc3a416b4633d`

The final original manifest seal
`c43207f38c74866ff6c58ed230435ec8191d84837be9712d663e423bc1cc8cf5`
was superseded **before final admission** solely to correct rights-provenance
fields and add robots hashes. All 31 row source and reference SHA pairs,
labels and partition assignments are unchanged; the superseded manifest is
retained privately and must not be evaluated. Current final source and gold
bytes were verified against the new seal. Rebuilding the annotation from the
same private capture inventory and historical exclusion object reproduced
all three current manifest SHA-256 values exactly.

No final extraction has run. Only the corpus/evaluation owner receives
validation and final record paths; candidate workers receive dev only.
Multiple languages of the same Wiki publisher do not establish broad
cross-publisher generalization; final domain-cluster uncertainty is
degenerate for this component alone and must be labeled accordingly.

## Annotation protocol and known labels

The source DOM owner was determined by inspecting publisher article templates
and their adjacent header/chrome, independent of native extraction output.
The annotation tool transcribes visible blocks in source order from the
unique source-owned article region(s), excludes script/style/hidden
noncontent, and separates explicit headings, paragraphs, lists, figures,
captions, table rows/cell spans, and quote markup. For Wiki pages, it
transcribes source main-namespace editorial sections until explicit local
sources/references headings, omitting infobox/navigation/date wrappers, and
retaining supported substantive gallery captions. This is source-anchored,
template-assisted labeling, not a claim of native-language semantic
sentence-by-sentence review of every article.

Title, explicit publication and modification fields, canonical URL, site
name, and author labels are kept independently. Conflicting/missing
explicit values are unknown rather than inferred; publication dates retain
literally expressed calendars/timezones, and should be scored separately
from semantic normalized date comparisons. Literal and machine-readable
labels do not always share format. Two Meduza source-owned article bodies
contain their embedded visible CC reuse note; this is a body-boundary
label limitation, not a claim that the note is editorial. No final gold
contains that policy note.

| Known metadata labels | Development | Validation | Fresh final |
|---|---:|---:|---:|
| Title | 18 | 18 | 31 |
| Author | 6 | 15 | 0 |
| Published date | 18 | 15 | 26 |
| Modified date | 18 | 15 | 0 |
| Canonical URL | 18 | 18 | 31 |
| Site name | 18 | 18 | 0 |

Unknown final fields are unscored; no metadata generalization claim for
the absent author/site/modified-date labels. Language is a source-edition
stratum, not a predicted metadata accuracy label.

| Source DOM structure | Dev | Validation | Fresh final |
|---|---:|---:|---:|
| Paragraph | 360 | 330 | 319 |
| Heading | 0 | 25 | 18 |
| Quote | 0 | 3 | 0 |
| List item | 0 | 74 | 149 |
| Image ref | 5 | 39 | 117 |
| Caption | 0 | 38 | 21 |
| Code | 0 | 0 | 2 |

These are source annotation element counts, not extraction accuracy or
one-to-one rendered alignment. Existing prior structure evaluator's
count-overlap is only a diagnostic. Explicit per-node text/path/source
role labels are available to independent evaluation for ordered structural
alignment. No labeled complex tables were obtained in these article
records; the separate corpus owner is handling table-rich civic coverage.

## Reproduction and retention

Run `annotate_multilingual_captures.py` from this directory with the
private raw capture directory, trusted local history pickle, external
output prefix, and the two frozen capture inventory files; it does not
call any extraction binary. The history pickle is created by the corpus
owner from trusted local manifests only and must never be supplied by an
untrusted party. The same stored inventory reproduces all byte-pinned
labels; mutable live endpoints are not treated as reproducible revisions.

Synthetic regression test command:

```sh
python -m unittest -v test_annotate_multilingual_captures
```

5 authored tests passed (main namespace and source boundary, explicit
article license, hidden/citation exclusion, body/metadata separation,
explicit table-cell spans).

Private source capture directories are mode 0700; admitted manifests and
HTML/reference files are created under 0077 umask. Keep all private text,
images, author names and case URLs out of logs, public benchmark artifacts
and commits. If a deletion/withdrawal is requested, quarantine all affected
seals, locate original URL or source/reference SHA in the private
inventory and remove original captures, admitted paired files, replay
copies and per-record derivatives; revoke any old seal and report a new
independent manifest. Do not reuse an admitted final after mutation. No
withdrawal has been requested or processed.
