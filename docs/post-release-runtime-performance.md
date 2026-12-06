# Post-release runtime and columnar performance lane

Reference is the **actual shipped v1.2.0** source
`6ee56064ec72394d6288608ffb031edc62208dee`, not the preceding draft
experimental commit. The release is public/non-prerelease; tag, BUILDINFO,
signed manifest, macOS arm64 archive and unpacked binary verified
independently on this host. GitHub's attestation verification returned
one valid result each for the manifest and selected platform archive;
both authenticated seven release subjects and exact tagged source SHA.
Six manifest checksum entries, downloaded archive and BUILDINFO
checksums, all internal archive checksums and binary version match.
Published shared-parser CLI smoke passes 8 successful and 4 expected
selector-quarantine checks; published ownership mask511 actual CLI
passes split, option and replay/collision/terminal/JSONL/V4 contracts.
Evidence `experiments/html_semantic/evidence/post-release-v120-verification.json`
pins hashes and workflow run. This is independent verification of one
host platform; the prior release process already verified every platform.

No sealed validation/final source is admitted to performance tooling.
Previously approved development captures remain valid historical
measurement inputs, and fresh resource cohorts require explicit new
dev custody admission. Default output and compatibility must remain
exact; candidate research stays opt-in. This lane owns benchmark and
test tools only, not product selectors or columnar implementation.

## Baseline actual released stages

Extend the existing actual V3 executor ordinary/allocation-counted probe
with the released one-to-one shared parser options, including native
plain-text and Markdown, explicit rendering and automatic (BOM-aware,
strict) charset mode. No simulated pipeline. Automatic mode does not
mean arbitrary legacy charset guessing: it omits the stage charset key
and exercises the release's actual strict decoder. Compare equivalent
sequential metadata and shared-stage profiles, distinguish successful
emitted metadata/content identity from the intentional atomic
failed-payload metadata difference. Ownership profiles remain explicit
comparison references with their previously versioned mask and options.

Baseline measurement pending.
