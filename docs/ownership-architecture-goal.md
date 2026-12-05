# Scrubbed ownership-first document extraction architecture

Repository: ~/repos/scrubd (schancel/scrubbed). Execute autonomously in parallel, not merely plan. Hard stop 10 hours; stop earlier when meaningful experiments converge or evidence establishes architectural boundaries.

Read the workspace and repository instructions and Software Factory skills. Read the prior reviewed implementations and reports from draft PRs #666, #669 and #671. Verify current state. The latest known #671 evidence tip is c8be4df03e4064805eea87a62df5916d1b2da1fd, frozen runtime aa4d4b72d60068e8ec5c735970c7ba5a191eb280. Keep v1.1.0 and the prior reviewed opt-in implementation as comparison references. All previous final cohorts are consumed, not new holdouts.

Scrubbed's GitHub Actions exemption applies only to Scrubbed. No default switch, release, FairGazette schema change, production ingestion, merge or deployment without separate acceptance.

## Objective and architecture

Evolve Scrubbed from selecting one main-content subtree into an ownership-first document decomposition and evidence preservation engine. Parse once where feasible, distinguish classification from ownership, identify independently meaningful regions, preserve alternate representations and important source evidence, and produce compatible projections. Keep the existing selector available as the reference and fallback; do not undertake an unbounded rewrite.

The user accepts modest latency costs for significant quality gains. Measure actual native resource costs, but prioritize substantive recall, precision, provenance, structural fidelity and independently justified metadata.

## Parallel workstreams

Use Software Factory coordination, ticket creation, implementation and review. Establish a shared solution contract with versioned interfaces, exclusive semantic/file claims, isolated worktrees, narrow handoffs and integration ownership. Do not let workers merge one another's changes. Dispatch independent evidence and implementation workers; replace or retry workers that return without execution.

### A. Shared immutable document analysis
- Evaluate a compact parse-owned flat fact index: node/parent/sibling/subtree handles, text spans, visibility, semantic and schema evidence, densities, interactive controls, source provenance, repeated structures.
- Reuse existing Lexbor, semantic facts, and document contracts. Avoid speculative data structures or an allocator rewrite. Compare shared traversal and metadata/extraction parse reuse against existing paths.
- Establish explicit ownership and lifetime boundaries. Scratch references must not escape to emitted children. Ensure bounded malformed-input behavior, cancellation, deterministic replay, and exact equivalent default outputs.
- Benchmark actual single-parse/shared-analysis variants, native allocation bytes/counts, parser entries, copies and retention.

### B. Ownership-first region detection
- Separate region role (editorial, discussion, supporting table/figure/quote, attribution, alternate representation, chrome, unknown) from ownership.
- Recover coherent editorial content spanning multiple containers and fragmented statistical/civic documents; maintain source order and retain meaningful ambiguous text.
- Evaluate contextual structural scores, bounded sequence selection, and lightweight classification only when independently labeled data justify them. Do not let a statistical score override explicit source ownership.
- Preserve editorial quotations and source-owned corrections rather than treating every reader-related string as a comment. Explicitly abstain on ambiguous region identity or authority.
- Compare actual outputs against the established selector and prior experimental semantic selector. Do not let repeated-template heuristics suppress recurring editorial content.

### C. Alternate representation reconciliation
- Identify independently evidenced representations of the same article: visible DOM, explicit structured articleBody, republishing markup/control, other source-provided text.
- Test conservative exact/near-equality and fingerprint/structural corroboration, including MinHash and SimHash where appropriate. Similarity alone never proves source ownership or equivalence.
- Choose a primary representation, preserve independently evidenced missing content and unique attribution separately with provenance and disagreement state. Do not silently discard the unmatched residual in a republish control.
- Test disjoint/nested foreign scopes, unrelated structured objects, hidden duplicate witnesses, same-page duplicates, and unique corrections. Preserve legacy fallback when provenance is insufficient.
- Assess whether an explicit alternate representation projection is preferable to destructive reconciliation. Do not introduce synthetic facts or invent editorial text.

### D. Discussion ownership and reply graphs
- Recover standalone forums, attached and detached comments, independently typed initiating posts, conventional reply collections, and Q&A.
- Represent independently evidenced authors, posting and modification dates separately, source-order topology, explicit parent identity, body boundaries, and source-node provenance.
- Unknown/ambiguous stays unknown; reject cycles, conflicting/forward IDs, borrowed metadata and foreign or nested unrelated scopes.
- Preserve editorial invariance under reader body/author/time/heading edits, including actual native MinHash, SHA/content and metadata. Keep structured reply evidence independent of editorial content and publisher tags.
- Use the existing opt-in V3 split and child lineage contracts as reference; preserve JSONL/V4/terminal constraints and atomic failure/replay.

### E. Structured document projections and metadata
- Explore a shared region representation that supports independently owned editorial Markdown, discussion documents, supporting tables/figures, attribution and metadata, with full source provenance.
- Preserve source order, complex tables/spans, quotations, headings/lists, captions and meaningful image references. Explicitly distinguish a lossy GFM projection from the source grid.
- Reconcile source-owned explicit metadata, separating publication/modified/observed/event dates, author identities, publisher/source identity, canonical and language. No inferred author or date, no borrowed reader or foreign metadata.
- Preserve opt-in join-control handling, literal pipe escaping, default CLI/library/API behavior and existing wire format. Any new experimental projection must be additive/versioned and independently tested.

### F. Independent corpus and evaluation
- Before candidate selection, independently construct fresh domain/publisher-family separated development, validation and sealed final cohorts. Screen exact/near duplicate content and historical domains; do not reuse any consumed final as a fresh holdout.
- Expand local news, Arabic, Persian, Russian, Chinese, African sources, civic/statistical documents, liveblogs, legitimate forums and detached discussions. Where practical annotate complete visible article/discussion/source regions, their ownership and alternates, full reply bodies, ordered topology and explicit metadata; distinguish incomplete annotations from whole-thread gold.
- Capture source provenance, rights/terms, dates, hashes, access restrictions, retention and deletion support. Keep source and reference HTML/text private; no paywall bypass. Publish only aggregate results and synthetic redistributable fixtures.
- Reuse the reviewed final evaluator, immutable candidate plan, hash-keyed one-shot admission and pre-admission native smoke tests from #671; extend them to measure region ownership and alternate reconciliation accurately. Independently review evaluator and exact candidate plan before final admission.
- Measure visible editorial macro/micro P/R/F1, ordered paragraph retention, begin/middle/end, false success/abstention; region correspondence and contamination, alternate preservation, complete reply precision/recall, exact/partial bodies and valid topology; source structural alignment and literal/semantic metadata accuracy. Report by language, domain/family, page type and size, with paired domain/family uncertainty and denominators. Never use raw Markdown URLs as visible body tokens, count overlap as identity, incomplete gold as complete, or invalid topology as correct.

### G. Performance, review, integration and downstream compatibility
- Use actual native stages and runtime contracts, not only microbenchmarks. Balanced interleaved same-input trials for legacy, prior opt-in, each independent architectural candidate, and combined/default/opt-in options.
- Record p50/p95, throughput, RSS, allocation requests/bytes, parse count, GC, retention/copy and deterministic event outputs; disclose host contention and absolute costs. Quality over marginal speed; no arbitrary 10% veto.
- Verify each accepted revision independently. Derive review perspectives from changed authority and failure modes. A separate verifier must investigate material findings and counterevidence; repair and rerun before freezing.
- Preserve malformed-input bounds, ownership, child identity, cancellation, replay, partial failure and backing-store lifetime. Run complete native unit tests, real CLI/manifest crash recovery, JSONL/V4/terminal gates, applicable Scrubbed GitHub Actions, and independent aggregate/resource audits.
- Extend FairGazette's existing test-only reader-reactions branch (f215fdc82e0ea45a68dab11ef8ae01b8fe083d74 or verified successor) only as necessary to demonstrate frozen-runtime compatibility. Preserve editorial fingerprints/metadata independent of reader text and source attribution, privacy, sample counts, retention/deletion, revision identity and async enrichment. No production changes or deployment.

## Iteration and convergence

For each independent quality/architecture lane:
1. Diagnose a reproducible failure from development evidence and research a specific published or mature open-source approach.
2. File an evidence-backed ticket or update the experiment ledger: hypothesis, scope, invariants, proof and acceptance metrics.
3. Implement the smallest independently testable prototype on an isolated branch; add fail-before/pass-after synthetic tests.
4. Compare baseline/candidate on the same development and independent validation inputs; measure quality and actual native resource costs. Reject non-generalizing changes or unsafe ownership/meaningful content loss. Retain negative evidence.
5. Independently review exact accepted revisions and remeasure repairs; don't expand scope silently.
6. Continue until three consecutive substantive experiments produce neither >=0.25pp editorial macro F1 gain nor material independently validated ownership, discussion, metadata or structural improvement and no high-value bounded hypothesis remains. If a larger architecture or data boundary is evidenced, produce concrete next-work contracts rather than unbounded rewrite. Do not stop other lanes merely because one converges.

Freeze exact integrated reviewed candidates and evaluation plan before opening the sealed fresh final once. No final-driven tuning or second admission. If results are negative, preserve them and keep the prototype experimental or reject it. The 10-hour hard stop takes precedence.

## Deliverables
- Reviewed working architectural prototypes, shared contracts and incremental adoption/deletion boundaries.
- Exact commits/draft PRs, tests and baseline/standalone/combined ablation tables, resource measurements and quality tradeoffs.
- Fresh corpus seals and independent one-shot final results, with honest limitations.
- Ledger of accepted/rejected experiments, review findings, verified corrections and remaining architectural hypotheses.
- FairGazette compatibility proof against frozen runtime.
- Explicit convergence/time-limit reason and recommended next integration, without a release/default switch/production deployment.

Start now. Execute the experiments and implementation; do not merely produce architecture documents or recommendations.
