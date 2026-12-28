---
okf_version: "0.2"
---

# Files

- [profile.dhall](profile.dhall)

# Improvement Request

- [Filter applicability checks by case and tag](filter-applicability-checks-by-case-and-tag.md) - Let developers check selected edits without staging unrelated cases and show the exact scope of the result in human and JSON output.
- [Require multiple diagnostic witnesses from the same failure](require-multiple-diagnostic-witnesses-from-the-same-failure.md) - Let a manifest require several output rows from one attempt or matching fields within one JSON failure while preserving stage and exit checks.
- [Reuse one incremental Cabal build per worker across baselines and candidates](reuse-one-incremental-cabal-build-per-worker-across-baselines-and-candidates.md) - A campaign over a large Cabal project pays a cold build for every distinct baseline, because baselines always run in a fresh workspace and the baseline key includes the case selector. Build the unchanged source once per worker in its retained build directory, run each selector's baseline tests against that build, and ship a Cabal build-reuse provider so a manifest can opt in.
- [Support checked edits that should leave tests passing](support-checked-edits-that-should-leave-tests-passing.md) - Give intentionally harmless edits a separate expectation that proves the input changed and the test still passed without affecting the mutation score.
