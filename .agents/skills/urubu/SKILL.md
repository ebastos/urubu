---
name: urubu
description: Use Urubu in any Blood project to review changes for regressions, find dead code, duplicates or complex functions, trace callers, prioritize refactors, or verify fixes.
---

# Analyze a Blood project with Urubu

## Find the target

1. Start at the user's requested path or the agent's working directory,
   never the skill directory. For a file start at its parent. Walk up to
   the nearest `package.blood` or `workspace.blood` within the project.
   For a workspace request use the workspace root. If starting above
   several unrelated packages, ask which to scan. If none is found,
   ask for the Blood project path. Never initialize a package.
2. Run commands from that root. Use `urubu --version` on PATH, not
   `./urubu` or a build from the target. If missing, point to
   https://github.com/ebastos/urubu#install and stop. Check `urubu doctor`
   for Blood and Git. Blood is required for ordinary scans; Git is needed
   for history, not a project check. Report missing prerequisites for the
   requested operation rather than silently changing scope or installing tools.

Urubu reads source without running the application or its tests. Blood can
update its project store; pass `--read-only-store` on scan and query
commands to avoid store writes and fail closed (exit 2) when the store is
missing or stale. Staged review always uses a disposable compiler store
and does not take `--read-only-store`.
Use `--offline` for frozen Blood queries without package downloads or
automatic toolchain switching. Read-only store protection alone is not offline.

## Choose the scan

For **“Use Urubu”** without a specific question, run the scan, not a
tutorial. In a Git worktree with a valid HEAD inspect
`git status --short --untracked-files=all -- .` for changes in scope.

- Changed Blood sources, manifests or project policy: run
  `urubu review --format json-v2 --limit 10`. This compares against HEAD,
  includes staged, unstaged and nonignored untracked Blood sources, and
  gates at warning.
- No relevant changes, no commits or no Git: run
  `urubu check --format json-v2 --limit 10`. Label this a project scan,
  not a list of regressions. A failed review is not a clean tree.

An explicit request takes priority. Run the matching command directly.
For a branch review use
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

H019 and H023 compare public type and operation shapes, including `@sealed` sealing changes. H017 and H018 compare manifest capabilities, authority and root Grant `via` reroutes from manifests alone. H020 detects new
explicit unsafe providers. Use A009 with `architecture.provider_boundaries`
to restrict providers locally; H011 reports new violations. For metadata-only
review use `--select H017,H018,H021,H022,H024,H025 --fail-on info` (manifest
capabilities and grants, lint exceptions, native
configuration, conflicting pins and workflow pin drift). This does not invoke the compiler.

Capture the process status before parsing stdout. Keep stderr separate.

- **0** means below the gate. Check for lower-severity findings.
- **1** means the completed scan reached its gate. Prioritize blockers.
- **2** means usage, configuration or analysis failed. Report the diagnostic.
  Treat other unexpected failures and malformed output as incomplete.

Require schema version 2 and `count == groups.length` for grouped JSON.
Read `gate_reached`, `total_groups`, `omitted_groups`, scope and coverage
(including `read_only_store`). A limit only changes what is displayed.
Rerun without the limit before claiming an exhaustive review. For flat scan
JSON use `--format json` and require schema version 1 with
`count == findings.length`. A zero coordinate means unknown. A zero limit
means no configurable threshold.

Use `urubu explain ID` and check the cited code before recommending an edit.
Trace production entry points, external consumers and test-only use before
removing code. `urubu impact SYMBOL` works on functions and non-function
declarations (`struct`, `enum`, `trait`, `impl`, `service`, `layer`,
`bundle`) with nested expansion; check impact scope for truncation, and
note that `impact --changed-since REV` reports removed definitions under
`removed` without walking them (pair with `urubu review` for `H003`/`H014`).
Compare both locations of a similarity match and consider whether they have
the same reason to change. Token similarity alone cannot establish semantic
equivalence.

For effect-boundary findings (`A008`, `H011`) configured under
`architecture.effect_boundaries` (`forbid_needs`, `forbid_fails`), remember
that `std.sys.Host` subsumes its 13 services for `forbid_needs` (narrowing
`Host` to a specific service is not an `H011` regression, while widening to
`Host` is). `C008` (`needs` + `fails` breadth > 5) is opt-in and retained
in `stats`.

## Verify a requested fix

Unless asked to edit, leave source unchanged. Lead with the target,
scope/base and gate result. For a bare invocation give up to three
priorities, not a JSON dump. Present findings by cause with rule, path, known
line, symbol, change evidence and the smallest useful next step. Call out
any coverage gaps. If nothing was found, state what was checked.

When asked to fix review findings, save the working-tree review **before
editing** with `urubu review --save FILE --format json-v2`, retaining the
chosen base and policy options (`--save` is working-tree only, not valid
with `--staged`). Use a new private path outside the project: `v2`
snapshots cache base-tree compiler evidence (symbols, signatures, findings)
alongside paths, policy and baseline text, which makes repeated `verify`
runs fast while keeping sensitive context out of the repository. After
editing run `urubu verify FILE --format json` from the same directory and
report resolved, improved, unchanged, introduced and worsened findings
along with the gate.

When fixing pre-existing `urubu check` or `hotspots` findings on a clean
tree, rerun the original check after editing. With a valid HEAD also
run `urubu review --format json-v2` to confirm the
refactor introduced no regressions (`H001`, `H009`, `H012`–`H014`,
`H003`/`H008`).

Verification pins the base tree. Changed policy, suppressions, baseline or
source coverage can invalidate the comparison. Explain the change and
rerun the original review when that happens. For staged reviews, rerun
the same staged command. Keep policy and baselines unchanged unless the
user explicitly requests changes. Run the project's own validation for
edits when authorized.
