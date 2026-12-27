---
name: urubu
description: Use Urubu to review Blood code health, check a change for regressions, prioritize refactors, investigate findings, or verify fixes and CI gates.
---

# Review Blood code with Urubu

## Choose the scope

Run from the target Blood package or workspace root, not a single file.
Use `urubu doctor` to check Blood and Git. If using a trusted local build,
substitute its executable path for `urubu`. Scans leave source alone but
Blood can update its project store. Scanning does not run the app or tests.

Pick the narrowest command that answers the question:

| Question | Command |
| --- | --- |
| What needs attention across the project? | `urubu check . --format json` |
| What findings occur in files I changed locally? | `urubu diff HEAD . --format json` |
| What got worse since a revision? | `urubu diff "$base" . --select H001,H002,H003 --format json` |
| Where should refactoring start? | `urubu hotspots . --format json` |
| Did a metric improve even below its limit? | `urubu stats . --format json` |

For a branch review, set `base` to the verified merge base with the intended
target branch. For local edits use `base=HEAD`. Plain diff includes existing
issues in changed files. Add `--compare` to include historical checks too,
or use the exact IDs above for only complexity, exact duplication and dead
code regressions. Selecting `H` alone does not trigger comparison. A removed
caller can make code in an unchanged file dead.

Check `git status --short` before relying on diff. It misses untracked files;
use a full scan for those and call out the coverage gap rather than staging
files. Shallow history can understate churn.

For CI, reproduce the project's exact command, config, baseline and gate.
Keep the root's `urubu.json` policy for ordinary reviews. Explicit `--select`
can revive disabled rules. Use an existing baseline to filter known findings
under comparable policy, not to hide a failed gate.

## Read the result

Capture the exit status before processing stdout. Keep stderr separate.

- **0:** Below the gate (default: error). Read the findings even on success.
- **1:** Gate reached. Process the report and identify the blocking findings.
- **2 or unexpected failure:** Report the failed analysis and diagnostic.
  Even focused source checks need valid compiler data. If comparison fails,
  a current scan cannot establish whether a regression occurred.

For JSON scans, require a v1 object with `schema_version`, `count` and a
`findings` array of that length. Treat missing or malformed output as
incomplete. A zero line or column means unknown; a zero limit means no
configurable threshold. Stats are measurements, not violations.

## Verify before recommending a change

1. Use `urubu explain ID` and inspect the reported symbol and its callers.
   For dead code, check entry points, hooks, tests and external consumers.
   For duplicates, compare behavior and reasons to change. For complexity,
   identify a decision or responsibility that can be tested independently.
2. Group related findings by cause. Lead with gate failures and verified
   regressions. Cite rule, path, known line, symbol and relevant measurement
   versus limit. Explain the impact and smallest useful change. Separate
   uncertain candidates from confirmed issues.
3. For a review, stop at recommendations. When asked to fix code, rerun
   the original scan with the same policy and base after editing. Report
   resolved, remaining and new findings, plus the gate result. Keep policy,
   suppressions and baselines unchanged unless explicitly requested.
