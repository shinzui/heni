---
id: 10
slug: reuse-incremental-cabal-builds-across-worker-baselines-and-candidates
title: "Reuse incremental Cabal builds across worker baselines and candidates"
kind: exec-plan
created_at: 2026-10-30T13:09:46Z
intention: "intention_01m66evactef78brqn46dzxeq6"
provenance:
  created_by:
    model: "gpt-6-astra"
    harness: "codex-cli"
    at: 2026-10-30T13:09:46Z
  revisions:
    - model: "gpt-6-astra"
      harness: "codex-cli"
      at: 2026-10-30T13:14:16Z
      mode: "update"
      note: "Add explicit bidirectional links between ExecPlan 10 and IR-1."
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T05:34:25Z
      mode: "update"
      note: "Cover IR-1 diagnostic parity in both orders, build configuration changes and report ownership for reused builds."
---


# Reuse incremental Cabal builds across worker baselines and candidates


This ExecPlan is a living document. Update Progress, Surprises & Discoveries, Decision Log, and Outcomes & Retrospective during implementation. Follow `agents/skills/exec-plan/FRICTION.md` for implementation friction and distill durable decisions into `docs/adr/` before completion.

## Purpose / Big Picture


Implement [IR-1: Reuse one incremental Cabal build per worker across baselines and candidates](../improvement-requests/reuse-one-incremental-cabal-build-per-worker-across-baselines-and-candidates.md). A baseline tests the unchanged snapshot. A candidate runs the same build and applicable tests after a checked edit. A manifest author will be able to run both in one private Cabal build directory per worker. A worker is one execution slot that processes cases sequentially. Its first local build starts cold, with no project artifacts. Later incremental builds update those artifacts as the inputs change.

For N cases on W workers with one stable build configuration and no infrastructure failures, allow at most W cold builds. Cases that select different tests or expect different failure messages still need independent baseline evidence. Both must benefit from the same build directory. Fresh execution remains the default and the reference for checking results.

The example will show how to count cold builds, compare each candidate's diagnostic with fresh execution in either case order, and identify the extra initialization when a build target changes. A receipt records a completed build. Missing or stale receipts must stop tests. Only the real compiled program can demonstrate that incremental recompilation produced the expected behavior.

## Progress


- [ ] Changed-input restoration preserves unchanged files and detects unexpected state, with adversarial filesystem tests passing.
- [ ] Baselines and candidates share private builds. Scheduler tests prove that selectors and expectations remain distinct, report owners resolve, and failed workers retire.
- [ ] A manifest-accessible Cabal provider has supervised execution, success receipts, explicit failure semantics, strict decoding, and report trust metadata.
- [ ] A real Cabal campaign matches fresh verdicts and diagnostics in both orders, meets the cold-build bound within each stable configuration and accounts for target switches separately. Guides, ADRs and integration checks agree.

## Surprises & Discoveries


## Decision Log


2026-10-30: Accept Cabal reuse as an explicit trusted-tool contract. Report that successful execution and source identity are checked while incremental artifact correctness is delegated to Cabal/GHC. Retain existing custom-provider verification semantics; do not silently weaken them.

2026-10-30: Share baseline build artifacts separately from baseline test results. Keep selectors in the existing baseline-result key. Use the current per-case scheduling order; after a mutation, restore baseline inputs and invoke an incremental build before a new baseline test. A previous baseline success alone cannot authorize testing mutated artifacts. “Once per worker” means one cold initialization, not skipping required incremental restoration builds.

2026-10-30: Keep full unexpected-state inventories while optimizing writes. Removing independent integrity checks or introducing cross-run caches is outside scope. Infrastructure retirement or a changed build contract can require another cold initialization; report those explicitly rather than claiming the W bound for such runs.

2026-12-28 — Keep the full expectation in the baseline result key. A diagnostic is a literal piece of output that the case requires alongside a specific stage and exit code. Changing that expectation alone must cause a separate baseline evaluation without invalidating compatible compiled artifacts. Test this independently of selector changes so the case order cannot hide a stale executable.

## Outcomes & Retrospective


## Context and Orientation


[ExecPlan 7](7-add-resource-aware-workers-and-verified-reuse.md) introduced the existing worker lifecycle, campaign-local sharing of passing baselines and private candidate builds. The two workloads in [IR-1](../improvement-requests/reuse-one-incremental-cabal-build-per-worker-across-baselines-and-candidates.md) vary different inputs. One uses 150 test patterns across 189 records. The other has thirteen edits targeting one report with different expected failures and a fourteenth targeting another component. These motivate small local tests. Neither consumer checkout nor any assumed speedup is required.

`src/Test/Heni/Runner.hs` owns execution and classification inputs. `runOne` currently calls `executeBaseline` inside `withWorkspace snapshot`, then uses `Build.withBuildCandidate` only for candidates. `BaselineKey` includes snapshot, commands, selector, expectation, evidence mode, inherited environment, prepared resources, and reuse policy. `src/Test/Heni/Internal/Baseline.hs` shares only passing baseline facts across a campaign. This result cache is distinct from retaining compiled artifacts.

In `src/Test/Heni/Report.hs`, `validateArtifacts` currently requires the owner of a reused baseline result to have a successful `baseline-build` stage. An owner that tested against an already verified build can lack that stage. Distinguish the case that ran the baseline test from the case and role that actually built the unchanged inputs. `src/Test/Heni/Result.hs` owns classification and run confidence. Preserve those rules across both paths.

`src/Test/Heni/BuildReuse.hs` defines the public four-field `BuildReuse` provider and private `BuildWorker`. It resets on command/environment changes, checks source inventories before and after execution, and calls a consumer verifier. `withBuildCandidate` currently deletes every non-retained top-level entry and materializes the whole staged inventory. `src/Test/Heni/Internal/Files.hs` defines `Inventory`, mapping relative names to bytes and executable bits, and supplies checked paths, inventories, and materialization. `src/Test/Heni/Workspace.hs` owns immutable snapshots and disposable directories. Never change the active checkout to run a mutation.

The runner currently calls `confirmBuild` for every normal exit, including nonzero exits. `test/scheduler/Main.hs` explicitly requires verified compiler-rejection evidence. Its existing custom provider tests also assert separate baseline workspaces; update those assertions only for providers that explicitly opt into baseline build sharing. `test/fixture/Main.hs` supplies subprocess behaviors for scheduler tests. `src/Test/Heni/Manifest.hs` currently lowers only workers, resources, and baseline-result reuse into `RunOptions`; `schemas/manifest-v1.schema.json` and `heni-cli/test/corpus/` describe and test that boundary.

[ADR 1](../adr/1-framework-neutral-core.md) keeps execution in the library. [ADR 2](../adr/2-evidence-owned-classification.md) gives infrastructure failures precedence over detection. [ADR 3](../adr/3-immutable-snapshots-and-staged-edits.md) requires immutable snapshots and checked edits. [ADR 4](../adr/4-posix-process-ownership.md) requires the shared process supervisor for builds, tests and cancellation. [ADR 5](../adr/5-campaign-ledger-and-report-trust.md) requires actual evidence, redaction and exactly one result per selected case.

[ADR 6](../adr/6-explicit-portable-wire-boundaries.md) requires strict manifest decoding and the same behavior through the CLI and library. [ADR 7](../adr/7-attempt-bound-test-evidence.md) ties test evidence to actual attempts. [ADR 8](../adr/8-scoped-resources-and-conservative-reuse.md) limits build reuse to Haskell providers with stronger content checks. Revise that exclusion for the named Cabal provider while preserving existing custom-provider checks, resource resets and campaign boundaries. [ADR 10](../adr/10-source-archive-release-boundary.md) requires examples and checks to work from extracted source distributions.

Dependency research used Mori to discover `mori://haskell/cabal/packages/cabal-install` and `mori://haskell/cabal/repos/cabal`. The latter's project-relative `cabal-install/src/Distribution/Client/FileMonitor.hs` (artifact-level URI pending) contains `checkFileModificationTimeAndHashUnchanged`: the function treats equal modification times as unchanged without hashing. Therefore do not assume same-size/equal-time edits automatically invalidate Cabal. Inspect the installed version and prove timestamp handling with the native fixture. No dependency bound or version pin is chosen by this plan. Before introducing any version restriction or workaround, verify releases against Hackage and upstream tags as well as Mori's local source.

## Plan of Work


### Milestone 1: Restore only changed inputs


Add a checked inventory-difference operation in `src/Test/Heni/Internal/Files.hs` and use it in `src/Test/Heni/BuildReuse.hs`. After independently validating the previous worker inventory, compare it with the staged inventory. Remove deleted files, write added or byte-changed files, and update executable bits without rewriting equal bytes. Handle file-to-directory and directory-to-file changes by deleting obsolete descendants before creating replacements. Remove obsolete empty directories where needed. All operations stay beneath the owned workspace and outside retained directories; reject symlinks and special files using existing checked-path rules.

On initial creation or retirement, retain the current full reset. Reject selected source paths overlapping retained roots rather than silently losing them. Preserve the post-restoration, post-preparation, and post-action inventories. Failed restoration retires the worker. Add coverage to `test/workspace/Main.hs` and `test/scheduler/Main.hs` proving unchanged files retain timestamps and identity, changed bytes/modes and deletions are correct, and unexpected files or links fail closed. Passing these suites independently completes this milestone.

### Milestone 2: Separate baseline builds from baseline test results


Add a distinct Cabal provider variant in `src/Test/Heni/BuildReuse.hs`. Keep the four-field `BuildReuse` constructor and custom-provider behavior. Replace single-constructor matches in the runner and scheduler tests with total accessors or explicit branches. Exercise the new worker lifecycle with the scheduler fixture before exposing a manifest option. Use a fixture build that writes and checks the staged input identity under `.heni-build` until milestone 3 supplies the real receipt protocol.

Define a stable build configuration by snapshot, provider and toolchain identity, effective build command (executable, arguments, working directory and environment), inherited environment and prepared resource bindings. Include each resource identity, version and epoch, the value marking its current external state. The input identity describes the current inventory. Pass it separately from the configuration so changing the edit does not force a cold build. A different Cabal target changes the configuration. Keep test-only selectors, expectations and commands out of this build comparison. Compare secret-bearing values only in memory. Never let changes in these values reuse a previous success. Unknown resource epochs and custom hooks disable baseline build skipping conservatively.

For opted-in providers, use `snapshotFiles` directly as the desired inventory for the unchanged build. Use the checked staged inventory for the candidate. Send both through the same worker transition. Track the currently successful built input identity and its owner build event. Only skip a baseline build when that identity and the full contract still match and verification succeeds again. Otherwise run the unchanged build incrementally, verify it, and only then run the selector's baseline test. Keep `BaselineKey`, `eligible`, `Baseline.shareBaseline`, `needsTest` and `baselineSelection` responsible for baseline results. For cases requiring tests, a change to either selector or expectation requires its own baseline test and selection check. An exact cache hit can bypass the baseline entirely. Keep resource preparation before baseline and candidate, cleanup accounting, cancellation, and structured producer checks intact.

For the Cabal provider, omit `HENI_SELECTOR` from both build environments. In `runStage`, bypass `withSelector` for these builds, exclude explicit selector overrides and keep inherited values filtered by `reservedEnvironment`. Supply the current `HENI_BUILD_INPUT_ID` to both builds. Preserve selectors for tests and replays and keep generic and custom-provider behavior unchanged. A cached baseline test result on a second worker says nothing about that worker's artifacts. Its candidate must still stage, build and verify its own inputs.

A failed or unverifiable baseline build retires retained state and clears its successful-build marker. A worker generation lasts from initialization until retirement or configuration change. Invalidate the previous success before each build. Ensure `withBuildCandidate` cannot write `dirty = False` over a retirement requested inside its callback. Handle failed stages returned normally as well as exceptions. Keep baseline failures distinct from infrastructure verification failures. Timeouts, cancellation, source mismatch, resource mismatch and cleanup failures retire state. Ordinary compiler rejection with trustworthy execution evidence does not itself require wiping Cabal's directory.

In `test/scheduler/Main.hs` and `test/fixture/Main.hs`, add scheduler tests for multiple selectors, resource/command/environment changes, cached baseline facts on a cold second worker, failed baselines, cancellation, and cleanup. With one worker and `ReuseBaselines`, run two cases with identical build, test and selector but different expected messages. Assert two baseline tests and one cold initialization. Repeat with the cases reversed. A third case matching the second key must share that passing result. Count actual stage events separately from build-directory initialization.

Prove the report path with a control followed by two cases sharing a new baseline key. The control leaves a successful unchanged build. The next case verifies that build and runs its own baseline test. The last case reuses the second case's passing baseline. Record the build owner directly by case, role, worker, generation and input identity on a verified skip. In `src/Test/Heni/Report.hs`, check that it resolves to a real successful build for those same inputs in that generation. Keep the baseline-result owner separate. Never fabricate stage events, logs or test attempts. Require `readReport` to accept this sequence and older reports and reject a missing, circular, failed or mismatched build owner. Passing the scheduler and runner suites with both paths completes this milestone.

### Milestone 3: Provide the Cabal execution contract


Create `src/Test/Heni/BuildReuse/Cabal.hs` and expose it in `heni.cabal`. Provide `cabalBuildReuse :: Text -> Either ConfigError BuildReuse`, validating a nonempty toolchain identity. Retain only worker-private `dist-newstyle` and `.heni-build`. Initially support Cabal builds rooted at the workspace with the default build directory; reject unsupported cwd/build-directory overrides with actionable configuration errors instead of allowing artifacts outside ownership. The caller promises all relevant package inputs are in the snapshot and the declared build covers every selected test. Document external mutable dependencies as outside this contract.

Wrap the existing supervised build stage in the library. Keep the declared command as an argument vector. Give the wrapper the validated workspace, current input identity and actual process outcome. Remove the prior success receipt before invoking the declared command. On a successful build with no supervisor errors and matching source inventory, atomically publish a versioned receipt under `.heni-build/` containing input identity, contract identity and a fresh invocation token. Use an opaque generation identifier for the in-memory contract so the receipt contains no secrets. Verify all three fields against runner-owned state before accepting success, including on a skip, and immediately before any test or replay. A mismatch on a skip must fail the case even if a rebuild could hide it. Missing, stale, malformed or symlinked receipts produce `InfrastructureError` and prevent the affected test from starting. A receipt cannot authenticate its own freshness by supplying the expected token.

Handle normal nonzero exits separately: never write a success receipt or run tests. The Cabal provider's explicit weaker contract accepts the current supervised invocation, unchanged staged inputs and actual exit/diagnostic evidence as failed-build observation. Feed that evidence through the existing classifier, preserving both expected `BuildRejection` and unexpected compile-failure behavior. Existing custom providers still run their verifier on nonzero exits. This distinction must appear in documentation and report metadata; a global “verify only successful exits” change is unacceptable.

Implement conservative timestamp preparation for changed Cabal inputs. Ensure actual filesystem-observed modification times differ from the previous built version, including parent directories for additions/deletions; leave unchanged files alone. Account for coarse timestamp resolution and monitor timestamps rather than assuming a nanosecond write is sufficient. Bring forward the two-case fixture and `--pair-only` check described in milestone 4 as soon as the provider can run. In the scheduler fixture, force a changed file back to its previous timestamp just before preparation. Run a real Cabal build before and after the edit. Require an observed timestamp change and the correct compiled value each time. Use a Haskell test helper here because the core archive suite runs without Python. If the chosen policy cannot pass, fix it or explicitly reject the unsupported environment. A receipt alone must not conceal a stale binary.

Extend `Execution`, `parseExecution`, `parseManifest` and `manifestRunOptions` in `src/Test/Heni/Manifest.hs`. Mirror this example fragment in `schemas/manifest-v1.schema.json` and exercise it through `heni-cli/test/Main.hs` with the shared `heni-cli/test/corpus/` fixtures.

```json
{"execution":{"workers":4,"buildReuse":{"provider":"cabal","toolchain":"declared-cabal-ghc-environment-v1"}}}
```

Omission or null disables build reuse. Reject unknown provider names, extra keys, missing or blank toolchain identities, and wrong types. `baselineReuse` remains independently responsible for caching baseline test results. Add a case with both options enabled. Name valid fixtures with the `valid-` prefix so `scripts/check-schemas.py` and the CLI suite apply the same expectations.

Report provider name, contract version, declared toolchain, trust kind `trusted-tool`, input identity, worker/generation identity, cold initialization versus incremental build versus verified skip, and retirement reason. Put provider settings in `metadata.execution` and per-role build observations in `metadata.caseDetails`. Preserve redaction and compatibility with older reports. Check `schemas/report-v1.schema.json` against emitted reports. Keep secret-bearing command and environment comparisons in memory. Successful CLI decoding and execution, receipt refusal, and the existing custom-provider rejection tests complete this milestone.

### Milestone 4: Prove native parity and document the contract


Create a small, base-only project in `examples/cabal-reuse/` using `examples/minimal/heni.json` as a starting point. Put the manifest at `examples/cabal-reuse/heni.json` with `sourceRoot` set to `target`. Under `examples/cabal-reuse/target/`, add `cabal.project`, `reuse-fixture.cabal`, `src/Subject.hs`, `app/Main.hs` and `test.py`. Use `cabal build exe:check-report --offline -j1` and `python3 test.py` as the declared commands. Have the test helper use `cabal list-bin exe:check-report` with the same project settings and execute the resulting binary directly. Running a second build from the test could repair stale artifacts and obscure the fault. Keep all outputs inside the allowed retained roots or Heni's logs.

Start with a compiled value of `"OK"` in `examples/cabal-reuse/target/src/Subject.hs`. Case A replaces it with `"AA"` and case B with `"BB"`. Both use identical commands, the selector `report` and the same expected exit code. The program prints the selector and the compiled value. It exits zero for `OK` and exits one with the single matching line `report AA` or `report BB` for the mutations. Set each test's `outputContains` to its own line. Run this pair through the CLI as soon as the provider works, before expanding the fixture. Force equal initial modification times in the native preparation test from milestone 3. If either order runs a stale binary, fix invalidation before continuing.

Add a survivor, unexpected compile failure, explicit build rejection, stale replacement and unchanged control. Use at least three selectors with visibly different labels. Place a valid case after each rejection or stale edit to expose any unnecessary reset. Keep the first campaign on a single build target. For a separate switch test, declare a second executable in the same project and change the build target and corresponding test invocation midway through a serial campaign. Use two cases per target so both halves exercise reuse.

Add `scripts/test-cabal-reuse.py` to write independent manifest variants and run the CLI. Keep generated manifests outside the captured project with the same relative `sourceRoot` so case order cannot change the source inventory. Reverse the actual `cases` array, since repeated CLI filters preserve author order. Run fresh with both options omitted, with only `execution.buildReuse`, and with both it and `execution.baselineReuse` enabled using the same toolchain label. Use one worker for the order and switch checks. Exercise the longer campaign with one and two workers.

Retain the reports and stage logs. Before invoking Cabal, record whether the private project build tree already contains build products. Correlate observations with worker and generation, and check Cabal output for first builds and recompilation of `Subject`. An unchanged helper module compiled with the executable can provide a second check that ordinary edits leave unrelated objects intact. Count cold starts, incremental invocations, verified skips and baseline result hits separately. Record timings and changed-file counts as observations. Fail on any unexplained cold start within a stable configuration.

Exercise receipt refusal separately. For example, after a successful unchanged control build, use a dedicated selector to have the fixture's test helper remove or replace the receipt on its second invocation. Count the two invocations in `.heni-build` so the first, baseline test leaves the receipt intact. The following distinct baseline must check the expected receipt before its test. In the scheduler test exercise publication and verification with a deliberately corrupted receipt between them and a test callback that counts invocations. Require zero invocations. Keep these faults out of the healthy build counts. Never add a production switch that bypasses verification.

Include the fixture and driver in `heni.cabal` under `extra-source-files`. Resolve fixture paths relative to the driver and accept `--heni` for an explicit executable. In `scripts/check-sdist.py`, invoke the extracted driver using the CLI binary already resolved for the standalone checks and the normal environment with Python available. This exercises the same workload outside the checkout.

Update `docs/user/build-reuse-guide.md`, `docs/user/manifest-reference.md`, `docs/user/scheduling.md`, `docs/user/reports.md`, `docs/capabilities/verified-build-reuse.md` and `docs/capabilities/compatible-baseline-sharing.md`. Revise ADR 8 with the trust distinction and receipt/failure contract. Maintain existing OKF document metadata/log/index conventions when changing guides. Update the improvement request with the implemented plan and evidence once acceptance passes. At completion record outcomes and triage any implementation friction.

## Concrete Steps


Run from the repository root in the project development environment with GHC, Cabal, Python 3 with `jsonschema`, OKF and Dhall available. Record the tool versions with the native results. Run the first test command after milestone 1, add the runner suite for milestone 2 and run both test commands below plus the schema check for milestone 3.

```bash
cabal --numeric-version
ghc --numeric-version
cabal test heni:heni-workspace heni:heni-scheduler -j1 --test-show-details=direct
cabal test heni:heni-runner heni:heni-unit heni-cli:heni-cli-test -j1 --test-show-details=direct
python3 scripts/check-schemas.py
```

Run the first two commands for the early milestone 3 check. Implement `--pair-only` to run just the diagnostic pair. In milestone 4, rerun that check, then run the complete workload and remaining checks. Use a new archive output directory on each run.

```bash
cabal build heni-cli:exe:heni
python3 scripts/test-cabal-reuse.py --pair-only
python3 scripts/test-cabal-reuse.py
cabal test all -j1 --test-show-details=direct
python3 scripts/check-docs.py
sh scripts/check-sdist.sh --output "$(mktemp -d)"
```

By default, locate Heni using `cabal list-bin heni-cli:exe:heni`. For each variant call `heni run MANIFEST --output NEW_DIRECTORY --json` and read the saved `report.json` through `heni report NEW_DIRECTORY/report.json --json`. Expect run exit 0 for the caught pair, 1 for the mixed campaign and 2 for injected infrastructure errors. Expect report rendering to succeed in all three cases. Fail the driver if any expected report, stage or diagnostic is missing. Print the evidence directory and a summary like the following after both serial orders pass with reuse enabled.

```text
A,B  baseline OK,OK  candidate AA,BB  cold 1
B,A  baseline OK,OK  candidate BB,AA  cold 1
```

Expect the selected Cabal suites to pass and both Python checks and the archive driver to exit zero. Verify the archive log includes the new workload.

Before version-specific implementation decisions, discover sources with `mori registry search Cabal`, `mori registry show haskell/cabal --full`, and `mori registry docs haskell/cabal`; inspect `cabal --numeric-version` and `ghc --numeric-version`. Verify proposed compatibility bounds against authoritative Hackage versions and upstream release tags. Never search or read `/nix/store`.

## Validation and Acceptance


Restoration tests check unchanged-file preservation, additions, deletions, modes, path-type transitions and unexpected-state rejection. Scheduler tests check correct baseline selection, source transitions, resource contracts, redaction, skipped-build provenance, and retirement before reuse. Keep old custom-provider equal-mtime and failed-build verification tests passing.

For each serial order require two actual passing baseline tests, each printing the pristine value and the requested selector, even with result sharing enabled. Compare each candidate by case ID with its fresh run. Require the same stage, exit code and complete diagnostic line, with no other case's line. Both must be `caught` with `generic-diagnostic`. Seeing two caught verdicts alone is insufficient.

Compare the full campaign by selected ID, verdict, detection kind, run status and semantic score, including its completeness flag. Expect `survived` for the harmless change, `unexpected-build-failure` for the broken semantic candidate, `caught` with `expected-build-rejection` for the intended rejection, `invalid-mutation` for the stale replacement and `caught` with `control-passed` for the control. A rejected build must have no candidate test. A stale edit must have no candidate build.

Missing, stale or malformed receipts yield `infrastructure-error` before the affected test. Verify current invocation tokens as well as input identities, including a stale receipt for identical input bytes. Build failure and timeout never produce success receipts. After a fault, require the next valid case on that worker to start a clean generation and match its fresh result.

For each uninterrupted single-configuration campaign using Cabal reuse with more cases than workers, require exactly one cold local build per worker that actually builds and at most W total. Prove the parallel run used distinct private roots. Count incremental returns to pristine inputs separately. A normal compiler rejection or stale edit cannot excuse a second cold build. In the serial two-target reuse run expect one cold start for the first target and another on switching targets, with the configuration change recorded separately from retirements after infrastructure faults. Confirm fresh parity on each side of the switch. Record the actual Cabal/GHC versions and native results, including coarse-time edits, in this plan and the user guide. Limit compatibility claims to the observed evidence.

## Idempotence and Recovery


Workspaces and receipts are temporary, private to one worker and one campaign. Never delete the user's source build directories. Repeated verification runs use new output paths because `runCampaign` rejects existing run directories. On failed reset, invalid receipt, unsafe path, cleanup failure or cancellation, discard the owned generation and its success marker; do not repair it by trusting old receipts. Preserve failure evidence in the report. Incomplete reports remain read-only evidence, not permission to resume commands. Restore normal execution by omitting `execution.buildReuse`; no persistent cache migration is required.

## Interfaces and Dependencies


The public opt-in constructor belongs to `Test.Heni.BuildReuse.Cabal`; shared lifecycle and worker contracts belong to `Test.Heni.BuildReuse` and `Test.Heni.Runner`. The manifest and Haskell API must select the same implementation. Preserve existing four-argument custom `BuildReuse` construction or document any unavoidable public API change with the project's version policy before release. Use an internal provider-kind dispatch for trusted Cabal outcomes rather than encoding behavior by matching arbitrary contract strings.

No new Cabal library dependency is needed: execute the declared external command through `Test.Heni.Process`. The provider must preserve argv, sensitive-argument redaction, time/output limits, cwd constraints and process-group cleanup. Any new runner-owned receipt-token environment variable must join `reservedEnvironment` and must not be overridable by a manifest. Keep baseline test result keys and built-input success state separate. Update exposed module and source-archive lists in `heni.cabal`, along with API consumers under `test/api/` when needed. This is a standalone follow-on to the existing reuse implementation, with no new MasterPlan dependency.

Revision 2026-12-28 — IR-1 added a workload where expectations vary under identical commands. The plan now checks fresh diagnostics in both orders, isolates target changes in cold-build counts and verifies report ownership when a baseline test uses an earlier build.
