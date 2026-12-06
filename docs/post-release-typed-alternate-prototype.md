# Isolated typed source-text evidence prototype

Base: reviewed alternate collector af83fda354b188b4b155fb36cd59c13949832a6f.
Frozen prototype: c567f4832ea0f2696828b0f48ec7d0f305e83a16,
native probe SHA256
`9c79399b3b57a9a26d6b4c18b0743a370cb153316c7d200b3c353c3e9bcac389`.
This branch is **not an accepted integration candidate**.

## Hypothesis and outcome

The new six-page prospective development family gave 18 remaining
known-corroborated marker occurrences in paragraph residuals, despite
62 recovered by exact lexical corroboration. No source paragraph had
the exact annotated text. Source captions/headings/inline elements had
correspondence; preserving structure is preferable to flattening it.

An initial prototype allowing only payload paragraphs to borrow
native typed source witnesses emitted **zero** typed spans on the
67-document broad development replay. Source-only DOM observation
then found payload native heading/caption tags, not just paragraphs.
A bounded alternate parser mode recognizes those types; it
requires an already independently declared editorial owner and
two ordinary prior paragraph witnesses. An exact normalized
single-candidate passage can point at a unique native source
heading or explicit figure caption. Other source text types are
not considered. Source and payload block kinds are reported
separately, not treated as equivalent document structure.

The optional `typedTextSpans` field contains byte offsets in the
inert serialized payload, native witness ordinal, sourceBlockKind
and payloadBlockKind. It **never** removes bytes from residual
ranges or updates paragraph relation, owner, routing, article body,
or previous proof. It is a separate probe flag, not wired into a
stage or the eight-option integrated candidate.

Independent review of the first version (bd37949) passed 9 native
modules and 176 × 16 previous-option fixture outputs; it found
opaque native fallback/hidden class and unclosed serialized
envelope counterexamples, independently confirmed. Corrected
a1af966 rejects opaque native path tags and known hidden class
markers and abstains when enclosing serialized grammar is
unclosed. The final c567f48 correction extends the opacity and hidden
class test through the declared owner and document ancestors, without
forbidding legitimate owner typing. All nine native modules pass;
the exact final probe repeats the aggregate counts below.

## Development results and decision

The complete aggregate source-only label comparison is in
`experiments/html_semantic/evidence/post-alternate-typed-prototype.json`.
The source labels are existing alternate labels, **not a dedicated
typed structure gold set**. There are no private URLs or excerpts.

| Development subset | Pages | Typed spans | Known corroborated | Conflicting known residual | Unlabelled |
|---|---:|---:|---:|---:|---:|
| Prospective distinct editorial family | 6 | 9 | 7 | 0 | 2 |
| Fresh static controls / negatives | 18 | 47 | 0 | 1 | 46 |
| Fresh negatives / placeholders | 19 | 0 | 0 | 0 | 0 |
| Historical static controls A | 4 | 0 | 0 | 0 | 0 |
| Historical static controls B | 3 | 12 | 0 | 0 | 12 |
| Historical editorial | 11 | 0 | 0 | 0 | 0 |
| Historical Arabic UI | 6 | 0 | 0 | 0 | 0 |
| **Total** | **67** | **68** | **7** | **1** | **60** |

The first unrestricted prototype produced 87 spans; withholding
unclosed enclosing grammar dropped all 19 historical A spans.
Native disabled parity and stripping-only wire parity hold on every
development case; raw and paragraph residual bytes are intact.
The one conflicting known residual marker remains present; no
semantic equivalence or removal occurred. Most proposed spans
are unlabelled, and no independent typed gold validation exists.

**Decision: do not merge, do not wire this prototype into the
release or eight-option campaign, do not interpret its markers as
proof of unique or duplicate editorial claims.** The remaining
boundary is typed structure annotations and consumer semantics, not
more aggressive normalization. A new schema/consumer review and
explicit authority for additive typed evidence would be needed.
A future fresh independent typed annotation should include captions,
headings, quotes, foreign/hidden card contexts, duplicate text,
and materially different meanings with the same normalized text.
The default paragraph residual should remain exactly preserved.

Reproduce against admitted private development only using
`evaluate_post_typed.py` with the two pinned native probes; the
script refuses validation/final and verifies source hashes.
