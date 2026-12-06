# Generalized discussion ownership lane — evidence ledger

Accepted outcome: recover conventional source-owned standalone discussions only
through independently corroborated template relations; retain source body,
author/time identity, source order and exact graph provenance. Preserve prior
architecture/default decisions. New flag `generalize-discussion` is owned by
coordinator and requires `include-discussion-graph`. No implicit enabling, no
default change, no release or downstream deployment. No fresh validation/final
source access by this lane.

## Source hypotheses and prior failure

Prior rejected conventional trial `27be7f1` expected precisely two directly
substantive inner post children, profile and body. In both historical approved
phpBB development groups **all 40 postings** also had a visible third
page-top link branch. The old guard returned before reaching independently
corroborated author/time logic. A native instrumented failure trace verified
that rejection in the new trial before source-role correction. Generic class
names alone are not enough: the published [phpBB prosilver topic template](https://github.com/phpbb/phpbb/blob/master/phpBB/styles/prosilver/template/viewtopic_body.html)
defines matching local identifiers, separate profile and posting roles, and two
posting self-permalink witnesses. The implementation conservatively checks their
relationships and a standalone topic shell, not a domain or language allowlist.
The [bbPress reply loop](https://phpxref.ftwr.co.uk/bbpress/src/templates/default/bbpress/loop-replies.php.source.html)
and [single reply template variation](https://github.com/WordPress/HelpHub/blob/master/themes/wporg-support/bbpress/loop-single-reply.php)
define separate lead/reply loops and author/body roles; the prototype
requires exact topic namespace, source IDs/classes and per-post permalink
corroboration. The previous [explicit microdata ownership](https://html.spec.whatwg.org/multipage/microdata.html)
route remains authoritative. No source markup or fixture copied from templates;
all committed fixtures are independently authored.

## Iterations (development only)

| Revision | Outcome | Decision |
|---|---|---|
| `d8259b9` | Historical phpBB 40/40 identified, 37 exact bodies, author/date 40/40 vs 0. Fresh independent German phpBB 0/30. | Preserve as rejected broad-generalization variant. Fresh failure was explicit forum rules sibling absent from first source family. |
| `442c9d6` | Recognize and retain introductory forum rules as unassigned context. Fresh German phpBB 30/30 identified, 30 exact, author/date 30/30; body macro F1 100%. | Add explicit collection-context role; no body attribution. |
| `fb5736f` | First bbPress strict global ID trial 0/21 due to topic heading echoing lead ID; exact direct heading echo chosen as source evidence, graph still suppresses nonunique IDs. Then fresh bbPress 21/21 identified, 18 exact, author21/21, body F1 100%. | Retain only exact direct heading echo; arbitrary duplicate/foreign ID rejects. Relative date remains unknown. Topic namespace is not reply-parent identity. |
| `f0951e6` | Independent review confirmed modal/toolbar contamination and discarded independent prose. Reject foreign scopes and disjoint primary landmarks/prose; constrain control structure. Stricter trial initially 19/21 bbPress; explicit inert empty iframe accepted without external fetching or importing text (21/21 restored). | Safety repair, synthetic negatives and empty embed positive. |
| `8d3fcb0` | Follow-up review: feed/popover and unlinked outside div leakage; lost short/linked correction in known pagination. Reject explicit foreign widgets even inside quotes; accumulate unassigned source prose by actual source block; preserve verified contextual labels, including action/pagination as unassigned. | Preserve exact body; rendered Markdown gains unassigned control labels instead of potentially losing source context. No wire extension. |

Reproduction: compile `experiments/html_semantic/generalized_discussion_probe.d`
against exact candidate and native Lexbor. Aggregate-only outputs in
`experiments/html_semantic/evidence/gen-discussion-r*.json`. Historical data are
development-only, not fresh validation. Each new source was independently
labelled by corpus lane.

## Actual registered stage verification

The actual V3 fused route was tested from integration stage snapshot
`370f79a77eba621a7acbb86d697213c8fd4c0426` plus exact lane graph source
`8d3fcb013e327de8cd19597f23043668294696b6`. Both modes enable source
metadata and graph options; only candidate enables generalized discussion.
`evaluate_generalized_discussion.py` verifies exact development manifest,
HTML and annotated gold hashes, invokes native stage, scores actual rendered
body/structured replies and graph evidence, reports aggregate only. Evidence
`gen-discussion-r5-actual.json`.

| Cohort | Prior identified/exact | Candidate identified/exact | Prior/candidate body macro F1 | Candidate visible rendered body F1 | Candidate graph explicit body |
|---|---:|---:|---:|---:|---:|
| Fresh German phpBB (5 pages, 30 posts) | 0/0 | 30/30 | 0 / 100.000% | 55.434% | 30/30 |
| Fresh English bbPress (6 pages, 21 posts) | 0/0 | 21/18 | 0 / 100.000% | 88.391% | 21/21 |
| Historical phpBB supplemental (6 pages, 21 posts) | 0/0 | 21/18 | 0 / 100.000% | 61.102% | 21/21 |
| Historical typed discussion (10 pages, 44 posts) | 44/6 | 44/6 | 97.159 / 97.159% | 92.081% (unchanged) | 44/44 |

All accepted fresh candidates emitted one forum child per capture, zero
graph-invalid status/false discussion on those positive-only cohorts.
Fresh phpBB authors and known literal posted times exact30/30, known null
initiators5/5. Fresh bbPress authors exact21/21, known null initiators6/6;
all relative timestamps unknown in gold, no literal-machine timestamp
claim. Six duplicate lead DOM IDs correctly absent from graph identity
(15/21 unique source IDs). No parent relation inferred from topic order,
quote, or parent-topic class. Recovered contextual labels are not body.
No claim of precision on fresh negatives until independent blind evaluation.

The authored-only real `generalized_discussion_stage_probe.d` passed on the
same snapshot: typed attached comment body/author/time/heading mutations leave
actual editorial bytes, StandardMetadata fields and native MinHash section
unchanged; both conventional forms produce a valid two-vertex graph; both
with added disjoint substantive untyped main preserve the exact prior
primary bytes and native signature, and no new forum classification.

## Boundaries and follow-up

- This is bounded precisely witnessed standalone phpBB/BBPress ownership,
  not an automatic arbitrary forum classifier. Existing typed detached/attached
  discussion routes are unchanged. Nested conventional replies, mixed editorial
  ownership, ambiguous independent prose, role=feed, popovers and malformed
  author/identity relationships abstain rather than discard content.
- No inferred parent, time, author or source ID. Global duplicate source IDs
  remain absent. No article fingerprints include newly recovered forum-only
  content. Unknown machine dates are not replaced with relative display labels.
- The newly retained contextual labels intentionally lower rendered body-only
  precision; the exact explicit body channel is separately available and remains
  100% token-F1 on measured development positives. Reducing context noise
  without risk of dropping short/linked corrections needs an independently
  versioned inert unassigned source context projection and atomic retention
  (not a new class-string heuristic). Existing narrow graph wire retained.
- Separate new publisher-family validation and final are corpus-owned. Before
  wider activation, prove complete source authority on conventional/detached
  independent families and negatives; absence of fresh labels is not success.

### Residual primary authority and independent replay

The exact package admission marker `5722b49` is true only for a newly admitted
conventional region. The coordinator's integrated residual guard retries prior
extraction without generalization when an otherwise valid conventional forum
would suppress a selected independent residual; other flags and shared parse
are retained. Exact integrated `ca2f64c59a1dd72e2f13943ae8468be6708d7316` was
archived and rebuilt, actual authored native fingerprint/primary proof reran
successfully, all four approved development cohorts reproduced the table above
exactly. No positive was lost to the residual guard. Full aggregate and exact
binary hash: `gen-discussion-residual-actual.json`.

Independent corpus owner evaluated exact integrated `18f1211` blind against six
complete typed discussions/31 replies (one publisher family). Prior and
generalized paths: count 6/6, identified29/31, exact rendered replies16/31,
body macro F1 93.094%, rendered visible F1 86.452%, raw75.844%; graph
corresponding29/31, explicit body exact17/31, author/time29/31, parent6/6,
zero invalid or false pages. No change; one-family interval unavailable.
This is a no-regression typed blind cohort, not conventional-family precision.
Independent final conventionals remain sealed with the corpus owner.

### Separate SMF follow-up — unintegrated

A bounded independent [SMF template research](https://github.com/SimpleMachines/SMF/blob/release-2.1/Themes/default/Display.template.php)
trial checks topic class, unique moderator form and topic action, exact body
`msg_` and heading `subject_` namespaces, corroborating post-profile extra
info and same-source self-permalink. Old 4-page/13-post historical development
captured no reply under strict same-directory link assumption. Exact source
pretty-path route differed from its same-origin moderation endpoint; explicit
message/topic namespace and source origin matching corrected this bounded
hypothesis without author/time inference. Final guarded trial identified
13/13, exact11/13, authors13/13, token body F1 100%; rendered visible F1
67.730%; unknown machine date and root identity preserved. Ten native linked
modules and authored positive/counterexamples passed. This is historical-only:
no independent rights/robots-eligible new SMF validation family could be
collected. Retain branch `experiment/gen-discussion-smf-trial` at `98fb405a17b7c39cd5030747d1811a102b9548aa`
and aggregate `gen-discussion-smf-unvalidated.json` there as future evidence;
do not integrate or enable it. Further conventional/attached generalization
requires newly labelled independent ownership scopes rather than broader CSS
fallbacks. This is a demonstrated data boundary, not a claim of convergence
across unsupported forum ecosystems.
