---
type: Friction Entry
title: "Base-only fixture builds used the host Cabal state directory"
description: "Native cold-build verification spent material time using the host Cabal state despite an offline base-only project and a repository-free configuration."
generated:
  by: "codex-cli/gpt-6.2-sol"
  at: "2026-12-28T06:27:41Z"
frictionId: FRIC-7
status: "resolved"
impact: detour
kind: tooling
origin: "mori://shinzui/heni"
affects: "mori://haskell/cabal/packages/cabal-install"
plan: "docs/plans/10-reuse-incremental-cabal-builds-across-worker-baselines-and-candidates.md"
workaround: "Give the base-only test harnesses a disposable CABAL_DIR and CABAL_CONFIG. Production commands keep the caller's declared environment."
resolution: "The base-only native test and campaign driver now use disposable Cabal state and configuration."
amended:
  - by: "codex-cli/gpt-6.2-sol"
    at: "2026-12-28T06:29:54Z"
    change: "Isolate Cabal fixture state and verify that the real diagnostic pair still matches fresh execution in both orders."
---
# Base-only fixture builds used the host Cabal state directory

## Attempted

Run the real Cabal fixture with cabal build exe:check-report --offline -j1, no active repositories, and an empty CABAL_CONFIG.

## Encountered

Individual cold build stages still took roughly 10 to 13 seconds, making repeated reference campaigns take minutes.

```text
A direct run against an empty CABAL_DIR on cabal-install 3.16.1.0 completed a cold build in 2.953 seconds and the unchanged invocation in 0.064 seconds.
```

## Workaround

Give the base-only test harnesses a disposable CABAL_DIR and CABAL_CONFIG. Production commands keep the caller's declared environment.
