# Explicit metadata recovery on development data

A high extraction rate on pages with explicit, correct metadata is a different
question from overall exact-match accuracy. Many reference labels are not
present in machine-readable metadata, and many publishers supply ambiguous or
conflicting variants. This development-only diagnostic estimates a narrow,
gold-correlated explicit-evidence conditional rate.

The independent lxml source inspection accepts document-head browser titles,
OpenGraph/Twitter title, head author names (not URL identities), explicitly
named publication dates, and supported typed top-level/editorial JSON-LD
headline, authors and datePublished. A typed Person/Organization name and
unambiguous intra-script identity references may supply an author; author arrays
must resolve completely. It excludes dateModified, unrelated schema types,
generic date names, body microdata, arbitrary DOM bylines and headings, and
recursively nested related article objects. JSON-LD inspection has a 256 KiB
aggregate source limit. It does not execute scripts or request page assets.
It validates explicit Gregorian ISO dates/timestamps (retaining the written
calendar date), and uses the existing conservative locale evaluator for gold
date labels not already in ISO form. Titles and names use the existing
casefold/whitespace normalization, not inferred equivalence.

For each field, three overlapping evidence descriptions are reported:

* **Matching:** at least one supported source value exactly matches the
  comparable reference.
* **Unconflicted matching:** all supported, normalized, valid source values
  equal that reference. Missing/invalid or unsupported values are not counted
  as conflicting.
* **Multi-channel matching:** at least two distinct supported source channels
  agree with the reference; another channel may disagree. Channels are
  markup conventions, not socially independent sources.

The reference is used only to classify these evaluation denominators.
Probe outputs are not used to choose source evidence. No runtime extraction
changes, publisher-specific rules or validation/final evaluations are performed.

## Measured development-only results

Initial `06271ab9dbfdd578259f17ea84ebe01517426c9b` versus current
`71d0990fafa07f9e93ebf3a84bbafb808c3dac6d` metadata probes, built with LDC
release optimization and the same Lexbor static library. Independent lxml
parsing succeeded on all 3,182 input pages.

| Dataset / field | Comparable references | Any explicit values | Matching exact initial → current / denominator | Unconflicted exact initial → current / denominator | Multi-channel exact initial → current / denominator |
|---|---:|---:|---:|---:|---:|
| WCXB title | 958 | 955 | 374 → 387 / 466 | 169 → 169 / 176 | 283 → 283 / 302 |
| WCXB author | 498 | 263 | 191 → 215 / 231 | 189 → 213 / 222 | 72 → 72 / 77 |
| WCXB publication date | 512 | 293 | 191 → 259 / 269 | 189 → 257 / 266 | 84 → 98 / 103 |
| Arabic title | 1694 | 1694 | 1146 → 1146 / 1266 | 472 → 472 / 472 | 898 → 898 / 943 |
| Arabic author | 427 | 314 | 88 → 88 / 95 | 88 → 88 / 88 | 16 → 16 / 16 |
| Arabic publication date | 1132 | 430 | 41 → 378 / 401 | 41 → 378 / 379 | 0 → 82 / 82 |
| Russian title | 503 | 493 | 256 → 256 / 256 | 107 → 107 / 107 | 132 → 132 / 132 |
| Russian author | 186 | 3 | 2 → 2 / 2 | 2 → 2 / 2 | n/a (0) |
| Russian publication date | 406 | 90 | 77 → 87 / 87 | 77 → 87 / 87 | n/a (0) |

On this narrow unconflicted subset, current recovery is 96.0% for WCXB
titles, 95.9% for WCXB authors, 96.6% for WCXB dates, nearly 100% for Arabic,
and 100% for supported Russian values (only two comparable matching author
examples, so that percentage is not general evidence of author quality).
This does **not** establish near-complete metadata recovery across all
pages, nor even all forms of explicit publisher evidence. Independent parser
success does not mean the native parser succeeded; the existing metadata probe
has no parse-status field, so its failed parsing and other absent output
cannot be separated in these counts.

With conflicting candidate values, WCXB recovers 218/290 titles and 2/9
authors; Arabic recovers 674/794 titles, 0/7 authors and 0/22 dates.
A different browser title often includes a legitimate publisher suffix and
does not prove the selected canonical headline is wrong. Conflict partitions
therefore describe disagreement of the surveyed strings, not a definitive
label of publisher error. Earlier narrowly scoped metadata prototypes found
no independent validation gain for further Arabic title reconciliation or
global publication timestamp variants; improving these development figures
alone would not justify landing another extraction rule. More genuinely
independent annotations for visible bylines, structured body metadata,
conflicting source evidence, publisher identity and modification dates are
needed before claiming broad fidelity.

## Reproduce

Use the private development manifests (do not use another split). The
original manifest SHA-256 values include any absolute paths, so relocation
can change their byte identity:

| Private relative manifest | Rows | SHA-256 |
|---|---:|---|
| optimization-split-v1/wcxb-dev.json | 958 | 59e255d0df2cad7f1458cf3bee4adcb6413c885f293e8afa8bbdcf8481086469 |
| optimization-arabic-v1/dev.json | 1714 | 51fdbfda281df32a811d1133ca5105b8725c232d68bebc11009827e474922df4 |
| optimization-russian-v1/dev.json | 510 | 8381f91e1131ff8e4581f9685e370deebfac0dc6654e56340841512b7facb2ee |

From a worktree pinned to each revision, build the existing metadata probe
with the project's native Lexbor library:

```sh
ldc2 -O2 -Isource -i -of=/private/path/metadata-probe \
  experiments/html_main_content/metadata_probe.d /private/path/liblexbor_static.a
```

Run the audit from this revision with lxml installed in the private evaluation
environment:

```sh
python experiments/html_main_content/audit_explicit_metadata.py \
  /private/path/dev.json /private/path/initial-probe /private/path/current-probe
python -m unittest discover -s experiments/html_main_content \
  -p 'test_audit_explicit_metadata.py'
```

The evaluator prints only aggregate counts and manifest hash. Do not save the
content-bearing native probe outputs outside private storage. Five synthetic
unit tests verify date validity, source-shape scope, conflicting identity
references, development-only enforcement, agreement denominators and privacy.
