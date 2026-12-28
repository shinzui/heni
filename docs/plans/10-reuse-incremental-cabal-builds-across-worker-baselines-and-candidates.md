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
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T05:59:15Z
      mode: "update"
      note: "Ground worker transitions, receipt checks and native cold-build evidence in the runner and a real Cabal experiment."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-12-28T06:07:12Z
      mode: "implement"
      note: "Implement checked restoration, worker-local Cabal receipts and native campaign verification."
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-28T05:59:15Z
      verdict: "changes-requested"
      note: "Guard Cabal timestamp collisions, classify retained workspace faults correctly and measure warm builds independently of Cabal first-run messages."
---


# Reuse incremental Cabal builds across worker baselines and candidates


This ExecPlan is a living document. Update Progress, Surprises & Discoveries, Decision Log, and Outcomes & Retrospective during implementation. Follow `agents/skills/exec-plan/FRICTION.md` for implementation friction and distill durable decisions into `docs/adr/` before completion.

## Purpose / Big Picture


Implement [IR-1: Reuse one incremental Cabal build per worker across baselines and candidates](../improvement-requests/reuse-one-incremental-cabal-build-per-worker-across-baselines-and-candidates.md). A baseline tests the unchanged snapshot. A candidate runs the same build and applicable tests after a checked edit. A manifest author will be able to run both in one private Cabal build directory per worker. A worker is one execution slot that processes cases sequentially. Its first local build starts cold, with no project artifacts. Later incremental builds update those artifacts as the inputs change.

For N cases on W workers with one stable build configuration and no retirements, allow at most W cold builds. A warm invocation can recompile changed modules or find everything up to date. Cases that select different tests or expect different failure messages still need independent baseline evidence. Both must benefit from the same build directory. Fresh execution remains the default and the reference for checking results.

The example will show how to count cold builds, compare each candidate's diagnostic with fresh execution in either case order, and identify the extra initialization when a build target changes. A receipt is a small file Heni writes after a successful build in the worker's directory. Missing or stale receipts must stop tests. Only the real compiled program can demonstrate that incremental recompilation produced the expected behavior.

## Progress


- [x] 2026-12-28 — Checked restoration preserves unchanged files, handles path-type and mode transitions, and rejects unsafe retained inputs. The workspace and scheduler suites passed.
- [x] 2026-12-28 — Baselines and candidates share private builds with verified receipts. The scheduler and runner suites passed with both providers, including distinct baseline keys, report and journal owner validation, resource and environment changes, and retirement.
- [x] 2026-12-28 — The manifest and Haskell API select the same provider. Native equal-time edits and a stalled clock passed, unsupported commands failed preflight, and the CLI, schema and receipt checks passed.
- [x] 2026-12-28 — Real Cabal campaigns matched fresh results in both orders, met the cold-build bound with one and two workers, and recorded a separate cold initialization on target change. Documentation, schemas and the full extracted-source archive check passed.

## Surprises & Discoveries


2026-12-28 — A review experiment with cabal-install 3.16.1.0 and GHC 9.12.4 built a temporary base-only executable importing `Subject` and an independent `Helper`. After each successful build I ran the binary located by `cabal list-bin`. Restoring the previous modification time hid a same-size change. After a compiler rejection, Cabal printed “first run” even though the next build reused `Helper.o`. This is evidence about Cabal alone. Heni integration remains untested.

```text
Subject source       observed build                         binary
OK                   compiled Helper, Subject and Main      OK
AA, same timestamp   Up to date                             OK
AA, later timestamp  recompiled Subject and Main            AA
BB                   recompiled Subject and Main            BB
missingSubject       exit 1, Variable not in scope          not run
OK                   (first run), compiled Subject and Main OK
```

2026-12-28 — `withEditedWorkspace` in `src/Test/Heni/Edit.hs` catches `WorkspaceError` around the consumer callback as well as edit application. A symlink detected by `checkedPath` while using a retained worker could therefore be reported as an invalid edit. Separate the two failure paths before adding receipt checks.

2026-12-28 — Base-only verification used the host Cabal state directory despite a repository-free configuration. Using disposable Cabal state reduced the setup cost and preserved the native diagnostic parity checks. See [FRIC-7](../friction-log/7-base-only-fixture-builds-used-the-host-cabal-state-directory.md).

## Decision Log


2026-10-30: Accept Cabal reuse as an explicit trusted-tool contract. Report that successful execution and source identity are checked while incremental artifact correctness is delegated to Cabal/GHC. Retain existing custom-provider verification semantics; do not silently weaken them.

2026-10-30: Share baseline build artifacts separately from baseline test results. Keep selectors in the existing baseline-result key. Use the current per-case scheduling order; after a mutation, restore baseline inputs and invoke an incremental build before a new baseline test. A previous baseline success alone cannot authorize testing mutated artifacts. “Once per worker” means one cold initialization, not skipping required incremental restoration builds.

2026-10-30: Keep full unexpected-state inventories while optimizing writes. Removing independent integrity checks or introducing cross-run caches is outside scope. Infrastructure retirement or a changed build contract can require another cold initialization; report those explicitly rather than claiming the W bound for such runs.

2026-12-28 — Keep the full expectation in the baseline result key. A diagnostic is a literal piece of output that the case requires alongside a specific stage and exit code. Changing that expectation alone must cause a separate baseline evaluation without invalidating compatible compiled artifacts. Test this independently of selector changes so the case order cannot hide a stale executable.

2026-12-28 — Keep one mutable build tree per worker and the current case order. Running all baseline tests up front would change resource lifetimes and when failures are observed. Copying a pristine build tree per case adds large writes and relies on relocatable artifacts. The chosen design can still invoke Cabal twice per case with distinct baseline keys. Measure these invocations separately from cold builds and require evidence of unchanged object reuse.

2026-12-28 — Use one worker state transition for both roles and the real receipt protocol from the first scheduler integration. An inventory describes files on disk even after a compiler rejection. Only a verified success can authorize a test or a skipped build. Keep the custom verifier on its existing path.

2026-12-28 — Keep provider construction in the public modules and the shared transition, timestamp and receipt machinery in internal modules. The report journal includes a dedicated build-reuse event for a verified skip, which preserves the real stage ledger.

## Outcomes & Retrospective

The local fixture passed with cabal-install 3.16.1.0 and GHC 9.12.4 on
arm64 macOS. Each diagnostic order ran two actual pristine baseline tests.
Fresh execution started cold four times per order. Both retained variants
started cold once and ran three incremental builds, producing the same full
`report AA` and `report BB` lines and exit codes as the fresh run.

The 12-case campaign agreed on selected IDs, verdicts, detection kinds, run
status and semantic scoring across all variants. Fresh execution started cold 23
times. Retained execution started cold once with one worker and twice with two.
The serial target-switch campaign used two cold starts and six incremental
invocations. Unchanged `Helper.o` identities and timestamps held across warm
invocations, including after rejection. Missing and stale receipts each stopped
the next baseline before testing and were followed by a clean generation.
The native suite forced equal timestamps before both edit orders and checked
bounded refusal with a stalled clock. A supervised build-timeout probe produced
no success receipt or test and the following case passed in a clean generation.

The full fresh run recorded 74.1 seconds summed across build and test stages.
The serial run with both reuse options recorded 19.9 stage seconds, 28 ms of
candidate staging and 16 retained input changes across transitions. These
durations are observations from the fixture.

[FRIC-7](../friction-log/7-base-only-fixture-builds-used-the-host-cabal-state-directory.md)
was resolved by isolating the base-only harnesses from the host Cabal state.
The full source archive check exited zero with cabal-install 3.16.1.0 and
GHC 9.12.4. It ran the native test on the restricted core tool path, checked
generated Haddock links, ran the packaged Cabal workload and its 15 reports
through the extracted schemas, and passed all four migration families and the
richer evidence trials. The local full Cabal suite, documentation checks, and
strict improvement-request and friction profile checks also passed.


## Context and Orientation


[ExecPlan 7](7-add-resource-aware-workers-and-verified-reuse.md) introduced the existing worker lifecycle, campaign-local sharing of passing baselines and private candidate builds. The two workloads in [IR-1](../improvement-requests/reuse-one-incremental-cabal-build-per-worker-across-baselines-and-candidates.md) vary different inputs. One uses 150 test patterns across 189 records. The other has thirteen edits targeting one report with different expected failures and a fourteenth targeting another component. These motivate small local tests. Neither consumer checkout nor any assumed speedup is required.

`src/Test/Heni/Runner.hs` owns execution and classification inputs. `runOne` currently calls `executeBaseline` inside `withWorkspace snapshot`, then uses `Build.withBuildCandidate` only for candidates. `BaselineKey` includes snapshot, commands, selector, expectation, evidence mode, inherited environment, prepared resources, and reuse policy. `src/Test/Heni/Internal/Baseline.hs` shares only passing baseline facts across a campaign. This result cache is distinct from retaining compiled artifacts.

In `src/Test/Heni/Report.hs`, `validateArtifacts` currently requires the owner of a reused baseline result to have a successful `baseline-build` stage. An owner that tested against an already verified build can lack that stage. Distinguish the case that ran the baseline test from the case and role that actually built the unchanged inputs. `src/Test/Heni/Result.hs` owns classification and run confidence. Preserve those rules across both paths.

`src/Test/Heni/BuildReuse.hs` defines the public four-field `BuildReuse` provider and private `BuildWorker`. It resets on command/environment changes, checks source inventories before and after execution, and calls a consumer verifier. `withBuildCandidate` currently deletes every non-retained top-level entry and materializes the whole staged inventory. `src/Test/Heni/Internal/Files.hs` defines `Inventory`, mapping relative names to bytes and executable bits, and supplies checked paths, inventories, and materialization. `src/Test/Heni/Workspace.hs` owns immutable snapshots and disposable directories. Never change the active checkout to run a mutation.

In `src/Test/Heni/Edit.hs`, `withEditedWorkspace` already computes a complete final inventory and derives `EditEvidence` from it. It still needs a disposable staging directory for checked edits, Git patches and hooks. The write reduction here applies to the retained tree. Measure staging separately and keep this independent check.

The runner currently calls `confirmBuild` for every normal exit, including nonzero exits. `test/scheduler/Main.hs` explicitly requires verified compiler-rejection evidence. Its existing custom provider tests also assert separate baseline workspaces; update those assertions only for providers that explicitly opt into baseline build sharing. `test/fixture/Main.hs` supplies subprocess behaviors for scheduler tests. `src/Test/Heni/Manifest.hs` currently lowers only workers, resources, and baseline-result reuse into `RunOptions`; `schemas/manifest-v1.schema.json` and `heni-cli/test/corpus/` describe and test that boundary.

[ADR 1](../adr/1-framework-neutral-core.md) keeps execution in the library. [ADR 2](../adr/2-evidence-owned-classification.md) gives infrastructure failures precedence over detection. [ADR 3](../adr/3-immutable-snapshots-and-staged-edits.md) requires immutable snapshots and checked edits. [ADR 4](../adr/4-posix-process-ownership.md) requires the shared process supervisor for builds, tests and cancellation. [ADR 5](../adr/5-campaign-ledger-and-report-trust.md) requires actual evidence, redaction and exactly one result per selected case.

[ADR 6](../adr/6-explicit-portable-wire-boundaries.md) requires strict manifest decoding and the same behavior through the CLI and library. [ADR 7](../adr/7-attempt-bound-test-evidence.md) ties test evidence to actual attempts. [ADR 8](../adr/8-scoped-resources-and-conservative-reuse.md) limits build reuse to Haskell providers with stronger content checks. Revise that exclusion for the named Cabal provider while preserving existing custom-provider checks, resource resets and campaign boundaries. [ADR 10](../adr/10-source-archive-release-boundary.md) requires examples and checks to work from extracted source distributions.

Mori resolves `mori://haskell/cabal/packages/cabal-install` and `mori://haskell/cabal/packages/Cabal`. In `mori://haskell/cabal/repos/cabal`, see `cabal-install/src/Distribution/Client/FileMonitor.hs` and `Cabal/src/Distribution/Compat/Time.hs` (artifact-level URIs pending). The local checkout identifies cabal-install as 3.19.0.0. Its `checkFileModificationTimeAndHashUnchanged` skips hashing for equal modification times, and `posixTimeToModTime` rounds up to 100 nanosecond ticks. Use the native test to verify installed behavior. No dependency pin or version range follows from the checkout or the single installed version.

## Plan of Work


### Milestone 1: Restore only changed inputs


Add a checked inventory-difference operation in `src/Test/Heni/Internal/Files.hs` and use it in `src/Test/Heni/BuildReuse.hs`. After independently validating the previous worker inventory, compare it with the staged inventory. Remove deleted files, write added or byte-changed files, and update executable bits without rewriting equal bytes. Handle file-to-directory and directory-to-file changes by deleting obsolete descendants before creating replacements. Remove obsolete empty directories where needed. Keep operations beneath the owned workspace and outside retained directories. Reject symlinks and special files using existing checked-path rules.

Use the snapshot already materialized by `withWorkspace` as the initial inventory. On retirement or configuration change, reset the owned workspace once and start from `snapshotFiles`. Reject selected paths under retained roots. Since `inventory` skips those roots before inspecting them, separately check that each existing root is a real directory before and after use. For changed files create a new regular file in the checked parent and rename it into place so a hard link cannot redirect a write or permission change. Reject multiply linked source files during retained-tree validation, including before in-place permission changes. Preserve the independent post-restoration, post-preparation and post-action inventories.

In `src/Test/Heni/Runner.hs`, for retained candidates return the checked `EditEvidence` from the staging callback and reconstruct the desired map by applying each `after` entry to `snapshotFiles` (delete for `Nothing`). Compare that complete result with the worker's previous inventory, including paths touched only by the previous case. This avoids another staging scan and ends the edit exception handler before worker IO. Keep the public `withEditedWorkspace` and `withBuildCandidate` APIs working. Fresh execution still uses the staged workspace directly. Translate unsafe retained state and failed restoration into infrastructure errors, retire the worker and preserve cancellation and cleanup errors.

In `test/workspace/Main.hs` and `test/scheduler/Main.hs`, verify unchanged file identity and timestamps, alternating edits to disjoint files, modes, additions, deletions and path-type transitions. Test source and retained-root symlinks, a hard link to an external sentinel and undeclared files. Require the sentinel to remain unchanged, the affected case to fail as infrastructure before testing and the next case to start clean. A stale replacement must still yield `InvalidMutation`. Passing both suites completes this milestone.

### Milestone 2: Separate baseline builds from baseline test results


In `src/Test/Heni/BuildReuse.hs` distinguish the trusted Cabal provider by constructor. Preserve four-argument `BuildReuse` construction and the custom provider's fresh baselines and verifier. Replace single-constructor matches throughout the runner, worker helpers and scheduler tests with exhaustive branches. Keep low-level custom-only entry points from accepting Cabal without runner verification. Require a nonblank toolchain identity. Retain only worker-private `dist-newstyle` and `.heni-build`.

Create `src/Test/Heni/BuildReuse/Cabal.hs` with `cabalBuildReuse :: Text -> Either ConfigError BuildReuse` and expose it in `heni.cabal`. In shared library code validate the declared build as a direct workspace-rooted `cabal build` with the default project and build directory. Call the validator in campaign preflight and reuse it for manifest checking in milestone 3. Start with explicit local component targets, `--offline`, positive `-jN` and standard optimization levels including `-O0`. Reject unsupported arguments with an actionable error that preserves sensitive argument redaction. Cover alternate build directories in both argument forms, project redirection, dry runs, dependency-only builds, shell wrappers and non-root working directories. This avoids issuing receipts for commands that can succeed without building the requested component. Never bypass validation in production.

In `src/Test/Heni/Internal/BuildTime.hs` implement timestamp preparation with plain path and time inputs. Before replacing a changed file, capture its modification time and those of directories whose entries will change. Keep the last observed build times for affected paths across deletion, recreation and failed invocations. After restoration, read back the actual times of changed paths and surviving affected parents. Ensure they advance beyond earlier observations at Cabal's precision. On collisions wait for the filesystem clock to advance, retouch just those paths and read back under a bounded monotonic deadline. Avoid future times, unconditional per-build sleeps and touching unrelated files. On expiry fail as infrastructure and retire. Include executable-bit changes. Record the time spent waiting separately from compilation.

Define a stable build configuration by snapshot, provider and toolchain identity, effective build command (executable, arguments, working directory and environment), inherited environment and prepared resource bindings. Include each resource identity, version and epoch, the value marking its current external state. The input identity is `inventoryDigest "heni-build-input-v1"` applied to the desired inventory. Use the same calculation for both roles. The snapshot identity also covers selection policy and cannot substitute for that digest. Pass the input digest separately from the configuration so changing the edit does not force a cold build. A different Cabal target changes the configuration. Keep test-only selectors, expectations and commands out of this build comparison. Compare secret-bearing values only in memory. Changing them starts a clean generation. With unknown resource epochs or unidentified custom hooks, disable baseline sharing and build skips. Isolate those cases from other generations because Cabal cannot observe an untracked change in external state. Report the reason and exclude these unstable contracts from the cold-build bound.

For Cabal, run the existing `Baseline.shareBaseline` decision first, after resource preparation. Keep `BaselineKey`, `eligible`, `needsTest`, `baselineSelection` and structured producer checks. An exact hit shares the passing fact only. On a miss, transition the worker to `snapshotFiles`. A different selector or expectation still requires its own applicable test and selection check. Publish a passing fact only after workspace cleanup and final inventory verification. Prepare the candidate resources again and check equality with the baseline bindings before touching retained artifacts. Once staging and resource checks pass, always build the candidate, including a control or a case using a baseline from another worker.

Replace the independent previous-inventory and dirty flags with one worker state in `src/Test/Heni/BuildReuse.hs`. A generation spans one uninterrupted use of a configuration on one worker. An active generation holds its configuration, current source inventory and optional verified success (input digest, invocation token and owner). Start a new generation after retirement or configuration change. Decide whether a baseline can skip from the state **before** restoring any files. Require the current inventory to equal the snapshot and the verified success to match its digest and configuration. Recheck the receipt. Restoring pristine bytes after a mutation always requires a real incremental build. Clear success before changing inputs or launching any build. Keep the new inventory after a trustworthy candidate rejection with no success marker. Make retirement final for that generation, including when a callback returns normally.

For Cabal builds in `runStage`, bypass `withSelector` and filter inherited `HENI_SELECTOR` through `reservedEnvironment`. Supply the current `HENI_BUILD_INPUT_ID` to both builds. Construct these additions per stage so the input ID cannot leak into tests or replay. Keep selectors there. Leave generic and custom commands unchanged. `src/Test/Heni/Process.hs` removes reserved names from inherited values only. Reject explicit build overrides of runner-owned names before launch. Compare the same effective environment used at launch, excluding the varying input ID. Reject a changed build contract between baseline and candidate as infrastructure.

Wrap the existing supervised `runStage` in the library. Remove the old success receipt before launch. After `stagePassed` and an independent source check, write a temporary file in the checked `.heni-build` directory and atomically rename it to `receipt.json`. Include format version, input digest, opaque generation identifier and a unique invocation token such as run ID, worker number, generation and monotonically increasing build number. Verify the fields against in-memory expectations after publication, on a skip and immediately before testing or replay. Check source again before replay. Reject missing, stale, malformed, nonregular or symlinked receipts and unsafe parents as `InfrastructureError`. Never allow a rebuild to hide failed verification on a skip.

Nonzero exits produce no receipt and no tests. With valid supervised evidence and unchanged sources, accept the actual Cabal exit and diagnostic as the failed-build observation. Preserve classification for `BuildRejection` and unexpected compilation failures. Always run the existing custom verifier on normal exits including failures. Retire after failed baseline builds, invalid observations, signals, timeouts (including tests and replay), cancellation, resource mismatch, source drift or cleanup failure. Inspect stage outcomes even when the final verdict differs from `InfrastructureError`. Preserve the classifier's verdict for ordinary baseline failure, timeout and replay failure. Keep the existing cache invalidation and cleanup accounting.

In `test/scheduler/Main.hs`, use a private test executable named `cabal` backed by `test/fixture/Main.hs` to simulate the subprocess while exercising the real receipt protocol. Restore PATH after the test. Cover selector changes, changed resource bindings and environments, a shared result on a cold second worker, failed baselines, cancellation and cleanup. Return a failure normally from a worker callback and prove the next case starts clean. For a rejected candidate followed by a valid case, require a warm rebuild and a fresh receipt. With one worker and `ReuseBaselines`, run two cases with identical build, test and selector but different expected messages. Assert two baseline tests and one cold initialization. Repeat with the cases reversed. A third case matching the second key must share that passing result. Count actual stage events separately from build-directory initialization.

Prove the report path with a control followed by two cases sharing a new baseline key. The control leaves a successful unchanged build. The next case verifies that build and runs its own baseline test. The last case reuses the second case's passing baseline. Record the build owner directly by case, role, worker, generation and input identity on a verified skip. In `src/Test/Heni/Report.hs`, validate every verified skip, even without a result cache hit. Require a direct reference to an actual successful, error-free Build stage for those inputs on that worker in that generation. Use a worker-local sequence number to reject future or superseded builds. A control's candidate build can own pristine artifacts. For a shared result, resolve the original baseline evaluation separately and require its applicable passing test. Do not infer execution order from selected IDs. Never fabricate stages or logs. Test `readReport` and `recoverReport` with valid evidence, older reports and missing, circular, failed or mismatched owners. Keep an interrupted journal readable by publishing owner metadata before references to it. Passing the scheduler and runner suites with both providers completes this milestone.

### Milestone 3: Verify native invalidation and expose the Cabal contract


Document the trust boundary. The user supplies a stable toolchain, project configuration, environment and external dependencies, a snapshot containing all local inputs and a target covering the selected tests. Tests and replays must consume that build without rebuilding or modifying it. The receipt proves completion under that contract. Heni cannot certify the behavior of project hooks, compiler plugins, external dependencies or arbitrary test programs.

Exercise the preparation routine with a real build before expanding CLI coverage. Use a Haskell test in `test/cabal-reuse/Main.hs` with its own timeout. Register it as `heni-cabal-reuse` in `heni.cabal` so it runs under the core archive check without Python and outside the scheduler's 120-second watchdog. Compile the same `Test.Heni.Internal.BuildTime` module into the test via `other-modules` to exercise it directly without a public hook. At the restoration/preparation boundary deliberately give a same-size change the previous timestamp, then run the production preparation and supervised build. Check the observed tick and execute the binary for `OK → AA → OK → BB`, also testing the reverse order. Force a clock that cannot advance in a focused test and check bounded refusal. Keep fault injection in test code. Run the two-case CLI fixture and `--pair-only` driver from milestone 4 immediately after manifest support lands.

Extend `Execution`, `parseExecution`, `parseManifest`, `checkManifest` and `manifestRunOptions` in `src/Test/Heni/Manifest.hs`. Mirror this example fragment in `schemas/manifest-v1.schema.json` and exercise it through `heni-cli/test/Main.hs` with the shared `heni-cli/test/corpus/` fixtures.

```json
{"execution":{"workers":4,"buildReuse":{"provider":"cabal","toolchain":"declared-cabal-ghc-environment-v1"}}}
```

Omission or null disables build reuse. Reject unknown provider names, extra keys, missing or blank toolchain identities, and wrong types. `baselineReuse` remains independently responsible for caching baseline test results. Add a case with both options enabled. Test semantic rejections such as unsupported commands in the CLI and library suites outside the shape-only corpus. Name valid fixtures with the `valid-` prefix so `scripts/check-schemas.py` and the CLI suite apply the same expectations.

Report provider name, contract version, declared toolchain, trust kind `trusted-tool`, input identity, worker/generation identity, cold initialization versus incremental build versus verified skip, and retirement reason. Put provider settings in `metadata.execution` and per-role build observations in `metadata.caseDetails`. Preserve redaction and compatibility with older reports. In `schemas/report-v1.schema.json` the two metadata objects currently accept arbitrary contents. Describe the optional new fields and validate real reports, including a malformed reuse observation that must fail schema validation. Exercise semantic owner checks in the reader. Keep secret-bearing command and environment comparisons in memory. Successful CLI decoding and execution, receipt refusal, and the existing custom-provider rejection tests complete this milestone.

### Milestone 4: Prove native parity and document the contract


Create a small, base-only project in `examples/cabal-reuse/` using `examples/minimal/heni.json` as a starting point. Put the manifest at `examples/cabal-reuse/heni.json` with `sourceRoot` set to `target`. Under `examples/cabal-reuse/target/`, add `cabal.project`, `reuse-fixture.cabal`, `src/Subject.hs`, `src/Helper.hs`, `app/Main.hs` and `test.py`. Import both modules from Main and list them in `other-modules`. Have Helper print a supplied string without importing Subject. Set `packages: .` and `write-ghc-environment-files: never` in the project. Use `cabal build exe:check-report --offline -j1` and `python3 test.py` as the declared commands. Have the test helper use `cabal list-bin exe:check-report` with the same project settings and execute the resulting binary directly. Running a second build from the test could repair stale artifacts and obscure the fault. Keep all outputs inside the allowed retained roots or Heni's logs.

Start with a compiled value of `"OK"` in `examples/cabal-reuse/target/src/Subject.hs`. Case A replaces it with `"AA"` and case B with `"BB"`. Both use identical commands, the selector `report` and the same expected exit code. The program prints the selector and the compiled value. It exits zero for `OK` and exits one with the single matching line `report AA` or `report BB` for the mutations. Set each test's `outputContains` to its own line. Run this pair through the CLI as soon as the provider works, before expanding the fixture. Force equal initial modification times in the native preparation test from milestone 3. If either order runs a stale binary, fix invalidation before continuing.

Add a harmless comment edit, a broken semantic candidate, an explicit build rejection, a stale replacement and an unchanged control. For the two compile failures replace the string literal with the unbound name `missingSubject`. Use a test diagnostic expectation for the first and `build-rejection` with exit 1 and `outputContains` set to `missingSubject` for the second. Confirm this against the fresh build log. Use at least three selectors with visibly different labels. Place a valid case after each rejection or stale edit to expose any unnecessary reset. Keep the first campaign on a single build target. For a separate switch test, declare a second executable in the same project and change the build target and corresponding test invocation midway through a serial campaign. Use two cases per target so both halves exercise reuse.

Add `scripts/test-cabal-reuse.py` to write independent manifest variants and run the CLI. Copy the target once into a temporary evidence directory and write variant manifests alongside that copy with the same relative `sourceRoot`. Keep all report directories outside the captured project. Reverse the actual `cases` array, since repeated CLI filters preserve author order. Run fresh with both options omitted, with only `execution.buildReuse`, and with both it and `execution.baselineReuse` enabled using the same toolchain label. Use one worker for the order and switch checks. Exercise the longer campaign with one and two workers.

Measure cold builds independently of the runner. Have the driver resolve the real Cabal executable before adding a temporary `cabal` program to the front of the child process's PATH for all variants. For `build` only, print a short machine-readable line to the stage log with the workspace directory's device and inode and the relative path, inode and modification time of any `Helper.o` below the local `dist-newstyle/build`. Then replace the process with the real Cabal and unchanged arguments. Forward `list-bin` silently. After successful builds have `test.py` record the same object data on stderr before invoking the binary. Use the direct stdout log for the selector and value. Keep all instrumentation in the fixture.

Correlate logs with the recorded worker and generation. For each worker in a healthy reused run, the first build starts without the object and compiles Helper. Every subsequent invocation within that configuration must find the same object and leave it intact, including after a normal rejection. Reject unexpected Helper recompilation, a missing object or a second cold start. Treat Cabal's “first run” message as context only. Count cold starts, warm invocations, verified skips and result hits separately. Record stage durations, staging cost and changed-file counts as observations. Keep reports and stage logs for inspection.

Exercise receipt refusal separately. In a serial control with a dedicated selector, have the baseline test save its receipt under `.heni-build`. On the second invocation (the control's candidate test), either remove the new receipt or substitute the saved one. The input digest is identical but the invocation token differs. Give the next case a different baseline key so it checks the expected receipt on a verified skip. Follow it with a valid case to demonstrate retirement. In the scheduler test exercise publication and verification with a deliberately corrupted receipt between them and a test callback that counts invocations. Require zero invocations. Keep these faults out of the healthy build counts. Never add a production switch that bypasses verification.

Include the fixture and driver in `heni.cabal` under `extra-source-files`. If the native Haskell test reads fixture files through `Paths_heni`, list those files under `data-files` instead. Resolve fixture paths relative to the driver. Accept `--heni` for an explicit executable and `--output` for a new or empty evidence directory, defaulting to a temporary directory. Give each run a new `runs/VARIANT` subdirectory. In `scripts/check-sdist.py`, invoke the extracted driver using the CLI binary already resolved for the standalone checks and the normal environment with Python available. Save the campaigns under the extraction and include them in `retain_evidence`. Pass actual reused reports to `scripts/check-schemas.py` with the extracted CLI corpus. The no-argument form checks the schema and manifest corpus only.

Update `docs/user/api-contract.md`, `docs/user/build-reuse-guide.md`, `docs/user/manifest-reference.md`, `docs/user/scheduling.md`, `docs/user/reports.md`, `docs/capabilities/verified-build-reuse.md` and `docs/capabilities/compatible-baseline-sharing.md`. Revise ADR 8 with the trust distinction and receipt/failure contract. Maintain existing OKF document metadata/log/index conventions when changing guides. Update the improvement request with the implemented plan and evidence once acceptance passes. At completion record outcomes and triage any implementation friction.

## Concrete Steps


Run from the repository root in the project development environment with GHC, Cabal, Python 3 with `jsonschema`, OKF and Dhall available. Record the tool versions with the native results. Run the first test command after milestone 1, add the runner suite for milestone 2 and run both test commands below plus the schema check for milestone 3.

```bash
cabal --numeric-version
ghc --numeric-version
cabal test heni:heni-workspace heni:heni-scheduler -j1 --test-show-details=direct
cabal test heni:heni-runner heni:heni-unit heni-cli:heni-cli-test -j1 --test-show-details=direct
python3 scripts/check-schemas.py
```

Run the first three commands in the following block for the early milestone 3 check. Implement `--pair-only` to run just the diagnostic pair. In milestone 4, rerun that check, then run the complete workload and remaining checks. Use a new archive output directory on each run.

```bash
cabal test heni:heni-cabal-reuse -j1 --test-show-details=direct
cabal build heni-cli:exe:heni
python3 scripts/test-cabal-reuse.py --pair-only
evidence="$(mktemp -d)"
python3 scripts/test-cabal-reuse.py --output "$evidence"
python3 scripts/check-schemas.py "$evidence"/runs/*/report.json
cabal test all -j1 --test-show-details=direct
python3 scripts/check-docs.py
sh scripts/check-sdist.sh --output "$(mktemp -d)"
```

By default, locate Heni using `cabal list-bin heni-cli:exe:heni`. For each variant call `heni run MANIFEST --output NEW_DIRECTORY --json` and read the saved `report.json` through `heni report NEW_DIRECTORY/report.json --json`. Expect run exit 0 for the caught pair, 1 for the mixed campaign and 2 for injected infrastructure errors. Expect report rendering to succeed in all three cases. Fail the driver if any expected report, stage or diagnostic is missing. Print the evidence directory and a summary like the following after both serial orders pass with reuse enabled.

```text
A,B  baseline OK,OK  candidate AA,BB  cold 1
B,A  baseline OK,OK  candidate BB,AA  cold 1
```

At review time both documentation bundles passed strict profile validation, but `scripts/check-docs.py` reported stale generated indexes before this plan edit. When updating the guides, regenerate the indexes with `okf index docs/user --write` and `okf index docs/capabilities --write`, inspect the changes and rerun the check.

Expect the selected Cabal suites to pass and both Python checks and the archive driver to exit zero. Verify the archive log includes the new workload.

Before version-specific implementation decisions, discover sources with `mori registry search Cabal`, `mori registry show haskell/cabal --full`, and `mori registry docs haskell/cabal`; inspect `cabal --numeric-version` and `ghc --numeric-version`. Verify proposed compatibility bounds against authoritative Hackage versions and upstream release tags. Never search or read `/nix/store`.

## Validation and Acceptance


Restoration tests check unchanged-file preservation, additions, deletions, modes, path-type transitions and unexpected-state rejection. Scheduler tests check correct baseline selection, source transitions, resource contracts, redaction, skipped-build provenance, and retirement before reuse. Keep old custom-provider equal-mtime and failed-build verification tests passing.

For each serial diagnostic pair require four build invocations. Fresh execution starts cold four times. With either Cabal reuse variant expect one cold baseline, a warm candidate, a warm return to pristine inputs and the second warm candidate. Require two actual passing baseline tests, each printing the pristine value and the requested selector, even with result sharing enabled. Read full lines from the stage log paths in `metadata.caseDetails`. The `witnesses` field in `src/Test/Heni/Internal/Codec.hs` only records matched text. Compare each candidate by case ID with its fresh run. Require the same stage, exit code and complete diagnostic line, with no other case's line. Both must be `caught` with `generic-diagnostic`. Seeing two caught verdicts alone is insufficient.

Compare the full campaign by selected ID, verdict, detection kind, run status and semantic score, including its completeness flag. Expect `survived` for the harmless change, `unexpected-build-failure` for the broken semantic candidate, `caught` with `expected-build-rejection` for the intended rejection, `invalid-mutation` for the stale replacement and `caught` with `control-passed` for the control. A rejected build must have no candidate test. A stale edit must have no candidate build.

Missing, stale or malformed receipts yield `infrastructure-error` before the affected test. Verify current invocation tokens as well as input identities, including a stale receipt for identical input bytes. Build failure and timeout never produce success receipts. After a fault, require the next valid case on that worker to start a clean generation and match its fresh result.

For each healthy single-configuration campaign using Cabal reuse, require exactly one cold local build per worker that actually builds and at most W total. Prove the parallel run used distinct private roots. Count incremental returns to pristine inputs separately. In the first successful build per worker verify Helper compilation, then require object continuity across the remaining builds. A normal compiler rejection or stale edit cannot excuse a second cold build. In the serial two-target reuse run expect one cold start for the first target and another on switching targets, with the configuration change recorded separately from retirements after infrastructure faults. Confirm fresh parity on each side of the switch. Record the actual Cabal/GHC versions and native results, including coarse-time edits, in this plan and the user guide. Limit compatibility claims to the observed evidence.

## Idempotence and Recovery


Workspaces and receipts are temporary, private to one worker and one campaign. Never delete the user's source build directories. Repeated verification runs use new output paths because `runCampaign` rejects existing run directories. On failed reset, invalid receipt, unsafe path, cleanup failure or cancellation, discard the owned generation and its success marker; do not repair it by trusting old receipts. Preserve failure evidence in the report. Incomplete reports remain read-only evidence, not permission to resume commands. Omit `execution.buildReuse` to disable retained builds. Omit `execution.baselineReuse` as well for fully fresh execution. No persistent cache migration is required.

## Interfaces and Dependencies


The public opt-in constructor belongs to `Test.Heni.BuildReuse.Cabal`. Shared lifecycle and worker contracts belong to `Test.Heni.BuildReuse` and `Test.Heni.Runner`. The manifest and Haskell API must select the same implementation. Preserve four-argument custom `BuildReuse` construction. Adding a provider variant affects exhaustive matches, so document the impact under the project's version policy and compile existing consumers with warnings enabled. Use an internal provider-kind dispatch for trusted Cabal outcomes rather than encoding behavior by matching arbitrary contract strings.

No new Cabal library dependency is needed. Execute the declared external command through `Test.Heni.Process`. The provider must preserve argv, sensitive-argument redaction, time/output limits, cwd constraints and process-group cleanup. Keep the invocation token inside the worker and receipt. No token environment variable is required. Keep baseline test result keys and built-input success state separate. Update exposed module and source-archive lists in `heni.cabal`, along with API consumers under `test/api/` when needed. This is a standalone follow-on to the existing reuse implementation, with no new MasterPlan dependency.

Revision 2026-12-28 — IR-1 added a workload where expectations vary under identical commands. The plan now checks fresh diagnostics in both orders, isolates target changes in cold-build counts and verifies report ownership when a baseline test uses an earlier build.

Revision 2026-12-28 — A native probe exposed stale same-time builds and misleading cold-build logs. The plan now checks timestamp advancement and unchanged objects, separates retained IO failures from edit errors and verifies receipts through one worker lifecycle.
