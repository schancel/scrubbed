# Post-v1.2.0 conventional discussion experiment

Baseline: `6ee56064ec72394d6288608ffb031edc62208dee`. The experiment only changes
an additional opt-in conventional protocol, leaving existing generalized and
ordinary extraction paths unchanged. No new final or validation samples were
inspected by this implementation lane.

## Source authority and bounded experiments

A source-owned table-row protocol has independently witnessed `/post/<id>/`
and `/post/<id>/quote/` links, unique row ID, direct author and post cells,
and separately marked explicit text. Both surrounding topic controls repeat
the same `/topic/<opaque>/reply/` address, with the same origin/route prefix
as post controls. No network request is made to any control link. Parent and
machine dates remain unknown unless authority exists. Surrounding profile,
attachment and topic text remains outside explicit body rather than being
silently discarded. The independent open-source structural reference is the
[Inyoka topic template](https://github.com/inyokaproject/inyoka/blob/master/inyoka/forum/jinja2/forum/topic.html).
A new conventional protocol cannot establish a news attribution from these
roles alone, and ambiguous primary coexistence must abstain.

| Round | Commit | Result | Decision |
|---|---|---|---|
| Historical legacy phpBB route hypothesis | `6f7824470e5ead78af87b354c37b94c2d29efb5f` | 0/25 posts on already-consumed historical final; archive disclosure independent of source collection | Reject, do not suppress disclosure |
| Table row direct roles + exact post route | `11bfbe17c2318dcba6210985e58e0472d63b6121` | 12/17 identified, 8 exact, 80% body macro F1; attachment context causes abstention | Refine |
| Preserve explicit attachment context, reject geometry ambiguity | `f161df95bdb8a00a4684f59d06473cec47ad9c98` | 17/17 identified, 13 exact, 100% token body macro F1 | Provisional |
| Double independent topic-route witness and context order | `ded50f5788982f447a8f00e2b55bac103514bb3b` | 17/17, 13 exact, 100% F1; authored negative mismatch/foreign/missing witness | Candidate for integration and independent review |

Fresh development denominator: 5 complete German-language pages / 17 posts
from one previously unseen publisher family, independently labeled and sealed
by corpus custody. All 16 independently known authors matched, one unknown
excluded from exact-match denominator; no independently known machine dates.
The candidate returns 17 explicit graph bodies and 17 distinct local IDs;
only independently witnessed relation/author/date is asserted. Exact body
match is lower than token F1 because spacing/rendering differ; rendered
visible body F1 is 74.63%, distinct from graph's explicit body F1. This is
not evidence of cross-family generalization. Historical 30/30 phpBB exact and
21/21 bbPress identified (18 exact) remain unchanged. The consumed archived
final is a diagnosis/regression cohort, never a new holdout.

Raw captures, source URLs, and reference content are kept only in the private
benchmark store, with independent provenance/rights and content-hash custody.

### Independent review corrections

- `631ab7636d9bcdbb5cae460c4a50aec628753085`: reject visible
  context under native control/profile exclusions, nested foreign scopes in
  author context, malformed authority and opaque path grammar. Prior candidate
  could silently omit correction text in legacy profile/control classes and
  accept malformed repeated addresses. All 12 independently authored negative
  fixtures now abstain; the original positive still emits both posts.
- `7c4894a6132b47e462d54bc74276db4ab1881a6e`: same conservative guard for
  native media and horizontal rules under excluded branches even without
  visible text. Four independent image/widget negative fixtures now abstain;
  ordinary in-context image positive retains both posts and native image URL.
  Synthetic unit gate passed ten linked modules. Both corrections preserve
  the full 17/17 fresh dev explicit body and historical phpBB/bbPress parity.

`experiments/html_semantic/post_discussion_stage_probe.d` runs through the
actual registered ownership selector and native MinHash annotator. It checks
unchanged typed editorial bytes, title/date/author and native MinHash when
reader text and metadata change, changed forum MinHash when its reply changes,
and exact prior primary bytes and native MinHash on two disjoint independent
primary variants. A separately supplied exact integration revision is
required before this authored proof can be called final integrated evidence.

`experiments/html_semantic/evaluate_post_discussion.py` compares two profiles
through the real registered ownership stage on independently sealed complete
**development** manifests only, verifying all HTML/reference bytes before
execution and publishing aggregates only. Validation/final remain in corpus
custody, and no fresh final was inspected for either correction.

### Exact registered-stage checkpoint

Integrated source `8b38b1bb7fedef83658ce0d3113697d219275668`; rebuilt native
quality probe SHA-256 `8d508cb3a3355ef5310188265a760a78a17dc24cfb48e1f316ca1f38105bb7a3`.
Native MinHash authored probe passed all four checks. Complete approved fresh
5-page development corpus (one family) gave 0→17/17 identified, 0→13 exact
bodies, body macro F1 0→100%, visible rendered macro F1 0→74.63%, 16/16
known authors, five valid graph regions, 17 explicit bodies, 17 outside-context
fields and 17 source IDs. No graph invalid or false-discussion pages. The
native residual primary guard did not reduce the recovery. Paired independent
family confidence interval is unavailable (one family); the 100-point change
is descriptive, not an estimate of general rollout impact. Both historical
dev cohorts remained exactly equal across the two opt-in profiles:
phpBB 30/30 exact bodies / graph IDs30; bbPress 21/21 identified, 18 exact,
graph IDs15 (non-unique IDs remain absent). Both have 100% explicit-body F1.

### Second independently admitted conventional family — rejected trial

A newly approved distinct SMF-family dev sample of six complete pages and
16 posts allows a new source-only hypothesis, beyond the previous historical
SMF trial. Exact form action, same-topic per-post permalink, explicit message
subject/body and profile routes were all structurally recognized. However,
every page contains independent visible login-form help outside the candidate
forum collection. Existing disjoint-primary safety vetoes all six, and the
actual registered stage therefore remains 0/16, F1 0→0. The guard was not
relaxed to force recovery. A distinct unassigned source-context carrier with
exact provenance and unknown editorial authority is needed; existing
reply-scoped outside-body or region projection cannot represent such context.
The non-integrated source experiment is retained on
`experiment/post-discussion-smf-rejected`, with synthetic full/minimal native
stage positive tests, source-loss negatives, and exact independent login
context abstention parity. Corpus custody reports no further distinct lawful
complete dev family is currently approved. Blind/final stay untouched.
