---
type: Guide
title: "Reuse private worker builds"
description: "Enable incremental Cabal builds or integrate a content-aware Haskell build provider."
docId: DOC-23
tags: ["haskell", "build-reuse", "content-identity", "ghc"]
generated:
  by: codex/gpt-6
  at: 2026-10-24T23:15:20Z
sources:
  - resource: examples/haskell-guides/GuideBuild.hs
  - resource: src/Test/Heni/BuildReuse.hs
  - resource: test/scheduler/Main.hs
  - resource: examples/cabal-reuse/heni.json
  - resource: scripts/test-cabal-reuse.py
---

# Reuse private worker builds

## Enable Cabal reuse

Set `execution.buildReuse` in the manifest. Haskell clients can set
`RunOptions.buildReuse` using `cabalBuildReuse` from
`Test.Heni.BuildReuse.Cabal`. Both enable the same provider.

```json
{"execution":{"workers":2,"buildReuse":{"provider":"cabal","toolchain":"my-cabal-ghc-environment-v1"}}}
```

Use a direct workspace-rooted command such as
`cabal build exe:check-report --offline -j1`. Use explicit local component
targets and the default project and build directory. The provider accepts
`--offline`, positive `-jN` and standard `-O` flags. Include all local inputs
in the snapshot. The toolchain label identifies the Cabal, GHC, package
configuration and external inputs you expect to remain stable. Test and replay
commands must consume the selected build directly. For an executable, locate it
with `cabal list-bin` and run it without rebuilding or modifying its artifacts.

Heni checks exact source inputs and writes a receipt after a successful build.
The receipt includes the input identity and a token for that particular
invocation. Heni verifies it before testing, replaying or using an existing
pristine build. Incremental artifact correctness relies on Cabal and GHC under
the declared contract, including the behavior of project hooks, compiler plugins
and external dependencies.

Each worker keeps one build directory per stable configuration. A baseline can
test a verified pristine build already in that directory. After a mutation, the
worker restores pristine inputs and builds incrementally before another baseline
test. `execution.baselineReuse` separately shares passing baseline results for
matching selectors, expectations and other test inputs. Omit both settings for
fresh reference execution.

Run the base-only fixture from the checkout:

```sh
cabal build heni-cli:exe:heni
python3 scripts/test-cabal-reuse.py
```

With cabal-install 3.16.1.0 and GHC 9.12.4, both diagnostic orders produced
`report OK` at each baseline and the same `report AA` or `report BB` as fresh
execution. Each serial retained pair used one cold build and three warm
invocations. The native Haskell suite also verified equal-time edits in both
orders. The fixture checks the unchanged `Helper.o` inode and modification time,
including after compiler rejection. The evidence directory contains the reports
and stage logs.

## Implement a custom Haskell verifier

`RunOptions.buildReuse` also accepts a consumer provider that verifies what a
custom build observed. Start with fresh execution, establish identical outcomes
under retention, then verify that stale observations fail before tests.

The runnable [GuideBuild.hs](../../examples/haskell-guides/GuideBuild.hs) implements
a narrow real GHC build contract for exactly `Subject.hs` and `Checker.hs`, with
base-only imports and fixed compiler flags. Its cache is addressed by staged
content identity; a new identity triggers forced compilation. A previously
completed entry for the same identity can reuse its compiled binary.
This demonstrates safe reuse of completed input versions rather than claiming a
general Cabal incremental invalidation algorithm or a universal speedup.

## Define the consumer build contract

Heni supplies `HENI_BUILD_INPUT_ID` for a retained candidate. The cooperating build
wrapper performs these steps:

1. Read the staged source and put exact copies under `.heni-build/<input-id>/`.
2. Compile the copied checker with GHC, an explicit import path, `-package-env -`,
   and `-fforce-recomp` on a cache miss. Outputs stay inside the retained directory.
3. Write a completion marker only after GHC succeeds. On a cache hit, require the
   marker, executable, and copied inputs to match.
4. Publish the active input receipt used to select the binary for the test command.

The compiler subprocess inherits the supervised wrapper's process group. Heni
bounds the whole build stage. The example contract identity includes the resolved
GHC executable path and `--numeric-version`, and version `guide-content-ghc/v1`
represents the fixed flags/input policy. A real integration must also represent
package databases, native tools/libraries, generated inputs, relevant environment,
and changed build-wrapper semantics in its contract. Those external inputs are
not made observable merely by reading the input ID environment variable.

## Supply a verifier

With `Build` imported from `Test.Heni.BuildReuse` and `W` from
`Test.Heni.Workspace`, the provider is:

```haskell
contentAddressedReuse :: Text.Text -> Build.BuildReuse
contentAddressedReuse toolchain = Build.BuildReuse
  toolchain
  [target ".heni-build"]
  (const (pure ()))
  $ \workspace expected -> do
    let root = W.workspaceRoot workspace
        key = Text.unpack expected
        directory = root </> ".heni-build" </> key
    observed <- readFile (root </> ".heni-build/active-input")
    completed <- readFile (directory </> "completed")
    binaryExists <- Dir.doesFileExist (directory </> "checker")
    same <-
      and
        <$> mapM
          (\file -> (==) <$> BS.readFile (root </> file) <*> BS.readFile (directory </> file))
          inputFiles
    pure $
      if observed == key && completed == key && binaryExists && same
        then Right ()
        else Left "build receipt or compiled input copies do not match the staged input"
```

`target` is the smart-constructor helper in
[GuideSupport.hs](../../examples/haskell-guides/GuideSupport.hs). This verifier
checks the active receipt, the completion marker, binary existence, and exact
compiled input copies. A wrapper that merely echoes the expected environment
value would not establish what its compiler built. The wrapper and verifier
are trusted cooperating code, not an attestation against a hostile build tool.

`prepareInputs` is a no-op for this content-addressed wrapper. Other providers
may need it, but it must not change selected source bytes or introduce undeclared
generated inputs. Only top-level `dist`, `dist-newstyle`, and `.heni-build` can be
retained. Use `RunOptions` based on `defaultRunOptions`, and set
`buildReuse = Just (contentAddressedReuse toolchain)`.

## Prove parity and refusal

```sh
cabal run heni:exe:heni-haskell-guides -- reuse .heni-runs/guide-reuse
```

The command executes three campaigns with distinct report directories:

| Campaign | Expected outcomes | What it checks |
| --- | --- | --- |
| `fresh` | `Caught`, `Survived`, `Caught` | Reference execution. |
| `retained` | `Caught`, `Survived`, `Caught` | Same faults/outcomes using private content-addressed artifact reuse. |
| `stale` | Three `InfrastructureError` results | Deliberately wrong active receipt is refused before candidate tests. |

The first and last candidate use identical faulty input; the retained build can
reuse its completed compiled entry. Inspect `last-candidate-build.stdout.log`
under `retained` for `content cache: hit`. Baselines remain fresh in this example;
it does not enable `ReuseBaselines`. Reports from fresh/retained campaigns are
`RunFailed` because of the intentional survivor; stale observation produces
`RunUntrustworthy`. The example executable exits 0 after verifying its expectations.

Heni independently checks staged source before/after use. Command/environment
changes discard retained artifacts; bad reset, observation failure, or unexpected
source/generated state retires the retained tree. Expected compiler rejection
also requires a valid observation when this provider is enabled. This sample
only attests successful compilations: a rejected compile writes no completion
marker, so use fresh execution for intentional compiler-rejection cases unless
your build integration can also provide a sound rejected-build observation.

The [scheduler conformance suite](../../test/scheduler/Main.hs) additionally
covers same-size/equal-mtime alternation, retiring stale trees, and verified
compiler rejection. [Scheduling contracts](scheduling.md) specify the runner's
full ownership and invalidation behavior.
