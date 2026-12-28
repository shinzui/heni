# Scoped resources and conservative campaign reuse

Status: accepted. Date: 2026-10-24.

Use callback-scoped providers for consumer-owned values. Campaign, worker and
case scopes make lifetime explicit; reset external state before baseline and
candidate, acquire declared providers in order and release in reverse order.
Namespace environment additions and serialize only nonsecret identity/version/
epoch metadata. Default resource capacity to one. Acquire multi-resource claims
atomically within a finite campaign, preserving deterministic result order.
Separate Heni processes require external coordination.

Case-local evidence belongs to one worker; shared result updates are atomic and
journal writes/progress callbacks are serialized. Cancel and join every worker
before finalizing. Preserve original cancellation and all cleanup errors.
Fresh private workspaces remain the correctness reference.

Reuse only passing in-campaign baselines whose complete input contracts match.
Compare sensitive command/environment values in memory, without portable weak
hashes. Require nonsecret toolchain identity, exact structured producer identity
and known resource epochs; disable reuse for unidentified custom hooks. Record
baseline-owner provenance, never invent a fresh attempt artifact for a reused
baseline. No cross-run verdict cache is provided.

Incremental builds have two explicit contracts. A custom Haskell provider
verifies its own content-key observation on normal build exits. The named Cabal
provider is available through Haskell and portable manifests. It checks a
successful supervised build and exact source identity, then records a receipt
bound to the worker generation and invocation. Incremental artifact correctness
relies on Cabal and GHC. Tests, replay and pristine-build skips require the
matching receipt. Normal candidate rejection can leave warm artifacts but
cannot authorize tests.

Restore only changed inputs and independently verify inventories. Advance
affected timestamps at Cabal's comparison precision and fail if the filesystem
clock cannot advance within the deadline. Keep artifacts worker-private. A
configuration change or unknown input contract starts a new generation.
Retire after invalid observations, interrupted commands, failed baselines or
cleanup failure. Fresh-mode parity and unchanged object continuity establish the
fixture's compatibility, with timing as a separate observation.

Artifact ownership and baseline-result ownership are separate. A verified skip
references the actual successful build by worker, generation, input identity,
role and sequence. A baseline cache hit references the case that evaluated the
baseline. Publish owner evidence before references so journal recovery can check
both.

Emit the final case progress event only after case-scoped resources have been
disposed. Teardown can revise a semantic detection to infrastructure failure;
observers must receive that same final case verdict. Worker/campaign teardown
remains run-level confidence evidence because those scopes span multiple cases.
