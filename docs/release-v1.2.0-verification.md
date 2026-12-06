# Scrubbed v1.2.0 release verification

- Release: https://github.com/schancel/scrubbed/releases/tag/v1.2.0
- Exact tag source 6ee56064ec72394d6288608ffb031edc62208dee;
  tree byte-equivalent to reviewed reconciliation 3c7417c826b0fe877de78343a2ac44546e60e9e9.
- PR #678 merged, all five applicable CI checks pass; 112 local native
  modules, 130 Python tests (9 skips), two independent native 48-module
  reviews and actual shared/ownership parity. No defaults switched.
- Release workflow 47592786090: all three platform archives, two Debian
  packages, checksum, attestation and publication succeeded.
- Independently downloaded all seven assets and checked six SHA256SUMS
  entries, all seven artifact attestations, three archive internal manifests
  and architecture. Actual version 1.2.0 shared metadata+Markdown and
  all-nine ownership split test (article and separate reader) passed on
  macOS arm64, Ubuntu24.04 Linux arm64/amd64 archives (libcurl4t64 installed)
  and Debian12 arm64/amd64 package installations. No deployment.
- Executable hashes: macOS fc8ca4d553b43274c562721a66868ddedb926325ba2bd8b2197eadc75c2615d8;
  Linux amd64 af06359ad18f952d2e7e03651d6795138a46dff8ee781a3ce3b4159be67201e0;
  Linux arm64 5ebb0cb9f11d33df389ba60231ec040c21b460676c33261f37a8cc42e55d86b8.
  Verify archive hashes separately using published SHA256SUMS.
- All reviewed options retained and opt-in; independent final did not
  demonstrate new-family generalization. Use separately versioned profiles.
  Parquet-d standalone package is not a shipped CLI Arrow/Parquet adapter.
  FairGazette offline compatibility branch 2608f019; no site deployment.
