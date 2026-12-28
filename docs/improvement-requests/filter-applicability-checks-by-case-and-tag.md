---
type: Improvement Request
title: Filter applicability checks by case and tag
description: >-
  Let developers check selected edits without staging unrelated cases and show the exact scope of the result in human and JSON output.
timestamp: 2026-12-28T04:55:56Z
generated:
  by: codex-cli/gpt-6.3-astra
  at: 2026-12-28T04:55:56Z
requestId: IR-4
status: proposed
origin: mori://shinzui/keiro
relatedPlans:
  - mori://shinzui/keiro/plans/346-evaluate-adopting-heni-for-keiro-dsl-mutation-testing
acceptanceCriteria:
  - id: AC-1
    statement: "Check and run select identical IDs in manifest order for the same valid filters."
    verification: "Compare repeated case and tag flags, their intersection and an unfiltered invocation. Unknown IDs and empty intersections must exit 2."
  - id: AC-2
    statement: "Focused checks stage only selected edits and explicitly identify partial coverage."
    verification: "Select a valid edit beside a stale one. Check the valid case alone, the stale case alone and both together. Expect exits 0, 2 and 2 and matching IDs in both output formats."
  - id: AC-3
    statement: "Selection preserves manifest validation, source isolation and the no-execution contract."
    verification: "Test invalid unselected definitions, missing commands, unsafe paths and unchanged source bytes. Use sentinel build and test commands to prove neither ran."
  - id: AC-4
    statement: "The work avoided by selection is observable independently of source size."
    verification: "On the same snapshot compare one selected case with the full manifest. Record staged case counts and elapsed time separately from a reduced-input experiment."
reviews:
  - kind: model
    reviewer: codex
    reviewed_at: 2026-12-28T04:55:56Z
    document_timestamp: 2026-12-28T04:55:56Z
    scope: technical-accuracy
    outcome: commented
    provider: openai
    model: gpt-6.3-astra
    effort: unspecified
    context: >-
      Author check only. Checked selectDefinitions and check dispatch in Heni.Cli, checkManifest in Test.Heni.Manifest and the scope of Keiro's applicability measurements.
---

# Filter applicability checks by case and tag

Proposed by [Keiro](mori://shinzui/keiro/plans/346-evaluate-adopting-heni-for-keiro-dsl-mutation-testing) during its mutation testing evaluation.

## Why this matters

A developer repairing one stale replacement can select it with `heni run`,
but `heni check` currently stages every case. In `src/Test/Heni/Manifest.hs`,
`checkManifest` captures a snapshot and prepares an edited workspace per case.
Testing applicability should not require maintaining a second manifest.

Keiro checked the same 14 literal edits twice with Heni 0.1.0.0. One serial
check took 26.369 seconds with 8,008 files and 0.066 seconds with only the
four replacement targets included. Both found all 14 edits applicable.
These single measurements varied source size only. They do not measure the
benefit of filtering cases or the cost of executing tests.

## Requested change

Extend `check` with the selection rules of `run` in
`heni-cli/app/Heni/Cli.hs`. Combine repeated values within a filter by union
and intersect the case and tag groups. Preserve author order. For example,
the following proposed command checks one generator edit.

```bash
heni check heni.json --case edge-index --tag generator --json
```

Validate the full manifest and retain command availability checks. Apply
edits only for the selected IDs. Identify the selection, total case count,
per-case applicability and diagnostics in the result. Keep `testsExecuted`
false. With no filters, preserve the complete check. A filtered success
makes no claim about unselected edits or the build.

Measure snapshot capture separately from repeated workspace preparation.
If a later optimization narrows the files copied for literal edits, preserve
source policy, path and symlink checks, exact occurrence counts, ordered
edits and final change detection. Fall back to full staging when the
necessary inputs cannot be determined safely. Keep `run` independent of
any reduced applicability snapshot.
