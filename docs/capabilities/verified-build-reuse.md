---
type: Capability
title: "Verified private incremental build reuse"
description: "Retain private worker artifacts with a custom content verifier or the trusted Cabal build contract."
capabilityId: CAP-12
provider: mori://shinzui/heni
status: shipped
stability: experimental
since: unreleased
packages: ["heni"]
interface: ["Test.Heni.BuildReuse.BuildReuse", "RunOptions.buildReuse", "HENI_BUILD_INPUT_ID", "Test.Heni.BuildReuse.Cabal.cabalBuildReuse", "execution.buildReuse"]
tags: ["mutation-testing", "haskell"]
generated:
  by: codex/gpt-6
  at: 2026-10-24T23:16:53Z
reviews:
  - kind: model
    reviewer: codex/gpt-6
    reviewed_at: 2026-10-24T23:16:53Z
    document_timestamp: 2026-10-24T23:16:53Z
    scope: content-and-metadata
    outcome: commented
    provider: openai
    model: gpt-6
    effort: unspecified
    context: >-
      Author self-review against the listed local source, test definitions, and
      examples, including evidence-path and dependency-link checks. Availability
      means implemented on the default branch, not a Hackage release. No
      independent approval or new execution of every cited test is claimed.
requires: ["CAP-1", "CAP-2"]
evidence:
  - kind: module
    resource: src/Test/Heni/Internal/BuildReuse.hs
    proves: "Restores and verifies staged source, retains approved private artifact directories, and requires build observation."
  - kind: test
    resource: test/scheduler/Main.hs
    proves: "Exercises same-size equal-mtime edits, fresh/retained parity, stale observation rejection, and retiring invalid trees."
  - kind: guide
    resource: docs/user/scheduling.md
    proves: "Describes verifier obligations, permitted directories, invalidation, and the Cabal trust boundary."
  - kind: guide
    resource: docs/user/build-reuse-guide.md
    proves: Worked Haskell adoption with compiled example source.
  - kind: example
    resource: examples/haskell-guides/GuideBuild.hs
    proves: Runnable public-API recipe with checked expected outcomes.
  - kind: test
    resource: scripts/test-cabal-reuse.py
    proves: Real Cabal verdict and diagnostic parity, independent object continuity and receipt refusal.
---

# Verified private incremental build reuse

Opt in to Cabal artifact reuse in the manifest or Haskell. Baselines and
candidates share one build tree per worker and configuration. Heni verifies source
identity and the receipt for a successful invocation before tests and replay.
Cabal and GHC are responsible for incremental artifact correctness.

A custom Haskell provider can retain candidate artifacts with its own
content-aware verifier and preparation callback. Heni checks its observation
before testing or accepting an expected compiler rejection. Source verification,
worker ownership and retirement apply to both provider kinds.

Builds on [typed campaigns](typed-campaigns.md) (CAP-1) and
[checked workspaces](isolated-checked-edits.md) (CAP-2). It can be adopted without
baseline sharing. Read the [reuse contract](../user/scheduling.md) and compare
retained execution against fresh results before adopting it.

See the [worked Haskell guide](../user/build-reuse-guide.md) and its compiled example.
