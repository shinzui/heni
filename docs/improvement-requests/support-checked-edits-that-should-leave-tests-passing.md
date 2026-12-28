---
type: Improvement Request
title: Support checked edits that should leave tests passing
description: >-
  Give intentionally harmless edits a separate expectation that proves the input changed and the test still passed without affecting the mutation score.
timestamp: 2026-12-28T04:55:55Z
generated:
  by: codex-cli/gpt-6.3-astra
  at: 2026-12-28T04:55:55Z
requestId: IR-3
status: proposed
origin: mori://shinzui/keiro
relatedPlans:
  - mori://shinzui/keiro/plans/346-evaluate-adopting-heni-for-keiro-dsl-mutation-testing
acceptanceCriteria:
  - id: AC-1
    statement: "The expectation requires a green baseline, a real edit, a successful candidate build and a passing test."
    verification: "Replace an unused hook with a throwing implementation and verify success. Call that hook and verify campaign failure."
  - id: AC-2
    statement: "Unchanged inputs, skipped required tests and infrastructure failures cannot satisfy an edited success case."
    verification: "Try an absent anchor, a net-zero edit sequence, a failed baseline, a build error, empty structured selection, timeout and cleanup error. Check verdicts and exit statuses."
  - id: AC-3
    statement: "Edited successes are reported separately and cannot improve the semantic mutation score."
    verification: "Run one caught mutation, one survivor, one unchanged control and one passing edited case. Verify the score remains 1/2 and the survivor still fails the run."
reviews:
  - kind: model
    reviewer: codex
    reviewed_at: 2026-12-28T04:55:55Z
    document_timestamp: 2026-12-28T04:55:55Z
    scope: technical-accuracy
    outcome: commented
    provider: openai
    model: gpt-6.3-astra
    effort: unspecified
    context: >-
      Author check only. Checked control validation in Test.Heni.Case and classification and semantic score accounting in Test.Heni.Result.
---

# Support checked edits that should leave tests passing

Proposed by [Keiro](mori://shinzui/keiro/plans/346-evaluate-adopting-heni-for-keiro-dsl-mutation-testing) during its mutation testing evaluation.

## Why this matters

A generated transition has replaced a legacy hook in Keiro. The scaffolder
still warns about the obsolete hook. To prove the hook no longer runs,
Keiro replaces its implementation with an exception, rebuilds and expects
the same behavior report to pass. A stale edit would make that proof vacuous.

The [current control](../user/manifest-reference.md) requires unchanged
source. Heni 0.1.0.0 rejects a control with an edit during `check` with exit
2. Conversely, a passing candidate under a normal test diagnostic is a
survivor. Neither result describes this intentional success.

## Requested change

Introduce a distinct expectation for an edit that must preserve passing
behavior. Require at least one checked edit and a changed final inventory.
Run the unchanged baseline and the edited candidate under the same build,
test and selection contract. Keep the existing unchanged control strict.
Leave the scaffolder warning and application-specific report checks to the
consumer's commands.

For a minimal fixture, let a test exercise the current implementation while
a dormant function returns a value. Replace the dormant body with an
exception. The case should pass. In a second fixture, route the current
implementation through that function. The unchanged baseline still passes,
but the edited candidate must fail.

Record the edit and both executions. Where structured selection evidence
exists, require actual execution of the intended tests. Keep unknown counts
explicit for generic commands. Report edited successes separately from
unchanged controls, detections and survivors in both CLI and stored results.
An unmet expectation must fail the campaign even when all ordinary mutations
are caught.
