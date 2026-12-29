---
name: urubu
description: Use Urubu to review Blood changes for regressions, investigate callers and duplicates, prioritize refactors, or verify a fix against a saved review.
---

# Review Blood changes with Urubu

Run from the target Blood package or workspace root. Use `urubu doctor`
to check Blood and Git. Substitute the path to a trusted build if necessary.
Urubu reads source without running the application or its tests. Blood can
update its project store. Staged review uses a disposable compiler store.

## Start with the change

Run `git status --short`, then `urubu review --format json-v2 --limit 10`.
This compares against HEAD, includes staged, unstaged and nonignored
untracked Blood sources, and gates at warning. For a branch review use
`--base REV` with the verified merge base of the intended target branch.
For CI reproduce its exact command, policy, baseline and gate.

| Question | Command |
| --- | --- |
| What would the index introduce? | `urubu review --staged --format json-v2` |
| What calls or references this symbol, including tests? | `urubu impact SYMBOL [--kind calls\|types\|traits\|impls\|all] --format json` |
| What is the blast radius of definitions changed since HEAD? | `urubu impact --changed-since HEAD --format json` |
| Where is similar logic? | `urubu similar SYMBOL --format json` |
| Did changed files copy existing code? | `urubu similar --changed-since HEAD --format json` |
| What else is in changed tracked files? | `urubu diff HEAD --format json` |
| What issues exist across the project? | `urubu check --format json-v2` |
| Where does churn coincide with complexity? | `urubu hotspots --format json` |
| How did a metric change below its threshold? | Compare two `urubu stats --format json` reports. |

Review reports historical regressions only. A removed caller can leave an
unchanged function unreachable or used only by tests. Plain diff can show
pre-existing findings and misses untracked files. Add `--compare` to diff
for history too. Keep project policy intact. An explicit `--select` can
revive disabled rules and `--ignore` takes precedence.

## Read evidence and coverage

Capture the process status before parsing stdout. Keep stderr separate.

- **0** means below the gate. Check for lower-severity findings.
- **1** means the completed scan reached its gate. Prioritize blockers.
- **2** means usage, configuration or analysis failed. Report the diagnostic.
  Treat other unexpected failures and malformed output as incomplete.

Require schema version 2 and `count == groups.length` for grouped JSON.
Read `gate_reached`, `total_groups`, `omitted_groups`, scope and coverage.
A limit only changes what is displayed. Rerun without the limit before
claiming an exhaustive review. For flat scan JSON use `--format json` and
require schema version 1 with `count == findings.length`. A zero coordinate
means unknown. A zero limit means no configurable threshold.

Use `urubu explain ID` and check the cited code before recommending an edit.
Trace production entry points, external consumers and test-only use before
removing code. Check impact scope for truncation. Compare both locations
of a similarity match and consider whether they have the same reason to
change. Token similarity alone cannot establish semantic equivalence.

## Verify a requested fix

For review-only tasks, present findings by cause with rule, path, known
line, symbol, change evidence and the smallest useful next step. Call out
any coverage gaps. Leave the files alone.

When asked to fix findings, save the working-tree review **before editing**
with `urubu review --save FILE --format json-v2`, retaining the chosen
base and policy options. Use a new private path outside the project.
Snapshots can contain paths, policy and baseline text. After editing run
`urubu verify FILE --format json` from the same directory. Report resolved,
improved, unchanged, introduced and worsened findings along with the gate.

Verification pins the base tree. Changed policy, suppressions, baseline or
source coverage can invalidate the comparison. Explain the change and
rerun the original review when that happens. For staged reviews, rerun
the same staged command. Keep policy and baselines unchanged unless the
user explicitly requests changes. Run the project's own validation for
edits when authorized.
