---
type: Improvement Request
title: Require multiple diagnostic witnesses from the same failure
description: >-
  Let a manifest require several output rows from one attempt or matching fields within one JSON failure while preserving stage and exit checks.
timestamp: 2026-12-28T04:55:54Z
generated:
  by: codex-cli/gpt-6.3-astra
  at: 2026-12-28T04:55:54Z
requestId: IR-2
status: proposed
origin: mori://shinzui/keiro
relatedPlans:
  - mori://shinzui/keiro/plans/346-evaluate-adopting-heni-for-keiro-dsl-mutation-testing
acceptanceCriteria:
  - id: AC-1
    statement: "A diagnostic can require every declared text row from one stage of one candidate attempt."
    verification: "Run a two-row fixture, then omit one row or emit it only during the baseline. Only the complete candidate matches."
  - id: AC-2
    statement: "A structured match binds all field checks to one JSON record and respects exact values."
    verification: "Test an exact match, a longer code with the same suffix, a wrong key, and a code and location split across two records."
  - id: AC-3
    statement: "Incomplete evidence cannot satisfy a diagnostic and existing literal expectations keep their semantics."
    verification: "Exercise wrong stage, wrong exit, malformed JSON, missing evidence, timeout and the existing version 1 CLI corpus. Inspect stored reports for the failed condition."
reviews:
  - kind: model
    reviewer: codex
    reviewed_at: 2026-12-28T04:55:54Z
    document_timestamp: 2026-12-28T04:55:54Z
    scope: technical-accuracy
    outcome: commented
    provider: openai
    model: gpt-6.3-astra
    effort: unspecified
    context: >-
      Author check only. Checked the literal diagnostic path in Test.Heni.Result and the baseline and witness requirements in the linked Keiro plan.
---

# Require multiple diagnostic witnesses from the same failure

Proposed by [Keiro](mori://shinzui/keiro/plans/346-evaluate-adopting-heni-for-keiro-dsl-mutation-testing) during its mutation testing evaluation.

## Why this matters

Keiro needs to know which error a deliberate change triggered. The current
[manifest reference](../user/manifest-reference.md) allows one literal
`outputContains` for a diagnostic. In `src/Test/Heni/Result.hs`, that check
accepts a substring. For example, `edge-attribution` also appears in
`replay-edge-attribution`. The two failures point to different bugs.

One Keiro proof requires both the failed ClearProperty operation and a second
row reporting forward/replay equality for its witness. Some cases require a
third diagnostic. A different proof emits JSON with a `failed` array. It
needs the expected code, witness key and source position on the same failure.
A consumer currently has to write a parser that emits a synthetic marker or
keep its shell runner.

## Requested change

Support both forms of evidence in portable manifests and the Haskell API.
For text, require every declared row in the chosen attempt. For structured
output, let the author identify an array and require one element to satisfy
all predicates together. Support exact string equality and a location within
a string field. The following small fixture must fail a request for
`edge-attribution` on key `b` at `spec.keiro:23:16`.

```json
{"failed":[
  {"key":"a","code":"edge-attribution","subject":"spec.keiro:21:16"},
  {"key":"b","code":"replay-edge-attribution","subject":"spec.keiro:23:16"}
]}
```

Keep stage and exit matching mandatory. A test diagnostic still requires a
successful build. Do not combine records, attempts, streams from unrelated
stages or baseline output. If capture limits prevent a trustworthy decision,
report that explicitly. Preserve existing literal matching for manifests that
use it. Show the unmet condition in human and JSON reports without requiring
consumers to reread raw logs.
