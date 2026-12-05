# Scrubbed v1.1.0 — published release verification

- [Release v1.1.0](https://github.com/schancel/scrubbed/releases/tag/v1.1.0)
- Immutable tagged commit: `806f4048322520c831135d17389ecf6e5aff7a8d`.
- Frozen extraction source: `14ee6107e875a977da9ed15dc73deb57dc652438`.
  The only differences between the frozen source and tag are three
  documentation files.
- [GitHub Actions release run 47516250289](https://github.com/schancel/scrubbed/actions/runs/47516250289):
  success on all three archive platforms, two Debian builds, checksum and
  attestation job, and publication. The release is not a draft.
- [Final evaluation and limits](extraction-optimization-final-report.md);
  [experiment ledger](extraction-optimization-ledger.md).

## Published artifact verification

Downloaded all seven release assets. BUILDINFO identifies the exact tag and
source commit. All six SHA256SUMS entries (five package assets and BUILDINFO)
verified; all seven GitHub artifact attestation verification commands
succeeded. All three extracted archives' internal SHA256SUMS entries passed,
and file architecture agrees with each platform.

| Artifact | Independent basic installation and extraction |
|---|---|
| macOS arm64 archive | Installed in private temporary prefix; version 1.1.0; split-article fixture published, 0 quarantined |
| Linux aarch64 archive | Ubuntu 24.04 arm64 disposable container, installed required libcurl4t64; version 1.1.0; fixture published, 0 quarantined |
| Linux x86_64 archive | Ubuntu 24.04 amd64 disposable container/emulation, installed required libcurl4t64; version and fixture passed |
| Debian arm64 package | Installed via apt in Debian 12 arm64 disposable container; version and fixture passed |
| Debian amd64 package | Installed via apt in Debian 12 amd64 disposable container/emulation; version and fixture passed |

The archives are dynamically linked; bare Ubuntu does not contain libcurl.so.4
by default. The Debian package dependency installation resolves runtime
dependencies. These are basic install/extraction checks, not exhaustive
platform performance claims. Build and test containers were not deployed.

Published macOS executable SHA-256
`9b7d3a67daa9908546ab4abea31f4630767bf392accdc4ba9e9ae451ba7f09b6`.
This is distinct from the locally built preflight binary, as expected.

## FairGazette downstream readiness (separate, not deployed)

Local isolated branch `editorial-intelligence/scrubd-v1.1.0`; candidate
`f046e943b9f2833fa4a1f02c62e115292d80ad93`, based on the existing
extractor/data-foundation candidate `19152d008c7ee8291e686a38826a63c48b61613b`.
Pin the full immutable Scrubbed release commit in Dockerfile.worker,
MAIN_MARKDOWN_EXTRACTOR_VERSION and retained-content measurement PROFILE.
Independent review verified only those three references changed.

Full local FairGazette CI passed (213 active Rust tests, 122 web tests,
TypeScript typecheck), and all 26 real-binary contracts passed against the
actual published macOS arm64 executable, in a fresh isolated PostGIS database
with all 29 migrations. Tests cover CLI raw/stream equivalence, metadata,
nested chrome, rights, revision replay, durable measurement and worker
CLI JSON. No main merge, push, staging/prod deployment, or founder-edit
change. This is a prepared local dependency candidate, not production status.

## Exact merged PR history in the release

| PR | Merge commit | Change |
|---|---|---|
| [#618](https://github.com/schancel/scrubbed/pull/618) | `3fac819175beb417ef4d63aae258504abdd34499` | Recover explicit article publication dates and headlines |
| [#619](https://github.com/schancel/scrubbed/pull/619) | `a7d8e72178d67e36b66ab658dde65613f01036ef` | Accept validated publication timestamp variants |
| [#620](https://github.com/schancel/scrubbed/pull/620) | `a333e1246a79aee3b88884fe70d7e29e62cd21da` | Recognize explicit editorial article metadata subtypes |
| [#621](https://github.com/schancel/scrubbed/pull/621) | `8afdb6843b2d519b8afd71af54ba5fe942b9645a` | Recover coherent prose across enclosing article wrappers |
| [#622](https://github.com/schancel/scrubbed/pull/622) | `10ea66eee117366665505477f1e1171e2c7ad7d1` | Add domain-separated optimization and structural evaluation tooling |
| [#623](https://github.com/schancel/scrubbed/pull/623) | `2382714145888a2c597c7d91317db34ac9e12060` | Reconcile site-decorated titles with explicit headings |
| [#624](https://github.com/schancel/scrubbed/pull/624) | `80f8fd863a4ea38aa345f2a517b74df0e4a3576b` | Recover missing authors from scoped article microdata |
| [#625](https://github.com/schancel/scrubbed/pull/625) | `dc1ea321e05687193f5681efe22169f29da76f63` | Exclude unambiguous inline-hidden article content |
| [#626](https://github.com/schancel/scrubbed/pull/626) | `2699dda13890e0de7fe1d3487415f1b9940a35ca` | Expose separate modification date as optional metadata extension |
| [#627](https://github.com/schancel/scrubbed/pull/627) | `151ae5a2e8cc7207bb4c9ca905bd8aaecc7fe11d` | Recover scoped article publication dates across languages |
| [#628](https://github.com/schancel/scrubbed/pull/628) | `c3e2b71f35de923a55d882e2e07823245c9126d6` | Recover explicitly typed forum replies without borrowing foreign scopes |
| [#629](https://github.com/schancel/scrubbed/pull/629) | `c416b255620b0e9e44f455be767d21a65f798fe0` | Recover substantial content on non-article pages |
| [#630](https://github.com/schancel/scrubbed/pull/630) | `14f0775aad8aa286128159b85f33bcb2439a119b` | Measure multilingual extraction quality and paired validation uncertainty |
| [#633](https://github.com/schancel/scrubbed/pull/633) | `3a2d7dbb8f35d1cc46ad8f6a91c1cc85730116e0` | Resolve structurally identical content ties within one scope |
| [#635](https://github.com/schancel/scrubbed/pull/635) | `812f3ec5418d7643889668b6df6dc82018629a23` | Preserve figure captions and valid inline Markdown contexts |
| [#636](https://github.com/schancel/scrubbed/pull/636) | `6b03c2dd0e6b56c40ba0b29259564c8c852e61c8` | Document optimization evidence and measure severe extraction failures |
| [#637](https://github.com/schancel/scrubbed/pull/637) | `cb0d1aed8d2d9913b695513e972919cc27e3e6b0` | Recover explicit local publication calendar dates |
| [#639](https://github.com/schancel/scrubbed/pull/639) | `28b5bf0dd46584c5002868fee35e4014b28eb156` | Restore rich Markdown regression checker and record comparator results |
| [#640](https://github.com/schancel/scrubbed/pull/640) | `e5cae66a372361a7962b8726ec603dc57b33bff3` | Opt in to valid headerless GFM tables without inventing source text |
| [#641](https://github.com/schancel/scrubbed/pull/641) | `8390e89f4a125dec12a2e2d9b3189e0c2aa3c44e` | Recover explicitly named publication dates in document head |
| [#642](https://github.com/schancel/scrubbed/pull/642) | `04ac85979c2460ecccd0eaf7a75af44d35264fd4` | Measure deterministic repeatability and size-scaled resource cost |
| [#643](https://github.com/schancel/scrubbed/pull/643) | `068b372974e5e350e627b73b2ed6787fdd9d38ba` | Recover coherent editorial prose across nested article wrappers |
| [#645](https://github.com/schancel/scrubbed/pull/645) | `5376d28e8c490e7db8b9e7037b30f22018783a4b` | Document bounded editorial recovery and remaining limitations |
| [#646](https://github.com/schancel/scrubbed/pull/646) | `0eecf5a06ddd9b2376b5a2f759e83b760034fbdb` | Exclude explicitly identified cookie consent overlays |
| [#648](https://github.com/schancel/scrubbed/pull/648) | `f0365dcafa49206aa6960e33f2488b7c98a24c6d` | Add reproducible Chinese development corpus and extraction research synthesis |
| [#649](https://github.com/schancel/scrubbed/pull/649) | `71d0990fafa07f9e93ebf3a84bbafb808c3dac6d` | Recover multi-section documentation within unique main landmarks |
| [#650](https://github.com/schancel/scrubbed/pull/650) | `49dd8e578a770c9b9327d5ed2babb9b356723257` | Compare native page-type extraction and audit raw selector scores |
| [#652](https://github.com/schancel/scrubbed/pull/652) | `6741b838cb81dde5b41338635f6f90274101aca8` | Recover qualifying local prose in legacy markup |
| [#653](https://github.com/schancel/scrubbed/pull/653) | `008d19cba08cb42ef4a6b722b5b4aff533e5155b` | Audit explicit metadata recovery and freeze convergence measurement |
| [#654](https://github.com/schancel/scrubbed/pull/654) | `14ee6107e875a977da9ed15dc73deb57dc652438` | Index consent overlay decisions once per immutable HTML tree |
| [#655](https://github.com/schancel/scrubbed/pull/655) | `806f4048322520c831135d17389ecf6e5aff7a8d` | Record converged extraction evaluation and release preflight |

## Private-corpus retention and deletion support

The source and reference snapshots remain in the private benchmark caches,
with per-record paths, source corpus/URL or host, raw HTML SHA-256 and
available capture-date/revision metadata. When upstream lacks a date or
original URL, the field remains unknown rather than inferred. For a
requested removal, locate the URL/host or digest in the original source
manifests and their dependent partitions, remove the corresponding local
HTML/reference copies (including original dataset caches/checkouts when
applicable), and regenerate affected manifests/exclusion inventories. The
frozen final manifest intentionally ceases to verify if its underlying data
changes; do not silently replace a removed record or reuse its aggregate as
a new benchmark result. This process does not require retaining publisher
content in Git or public reports. No deletion was requested or performed.
