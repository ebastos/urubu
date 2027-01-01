# Policy history (H015)

H015 answers: **did this revision add a way to hide findings?** It compares one
immutable Git tree with the current working tree and reports policy weakening.
It does not judge whether an exception is justified, and it does not run the
analyzed application or its tests.

## Invocation

```sh
urubu diff REV . --select H015 --format json
urubu diff REV . --compare --select H015 --fail-on warning
urubu check . --changed-since REV --select H015
```

H015 requires a revision. `--compare` includes H015 together with H001-H003
unless selection, ignore or configuration excludes it. Selecting the `H`
family alone does not start a historical comparison. H015 findings are
ordinary v1 findings with `rule: "H015"`, severity `warning`, and `limit: 0`.
`actual` is the number of new suppressions for an inline finding and `1` for a
configuration finding.

The audit protects itself. If H015 was enabled in the old revision, a current
`urubu.json` that sets H015 to `off` does not remove it from `diff --compare`,
`review`, `review --staged`, `review --save` or `verify` planning, and one
that sets it to `info` cannot lower the self-audit findings below warning.
Explicit `--ignore H015` still wins, an explicit `--select` still controls the
plan, and `--severity` still filters the emitted findings. A rule that was
already `off` in the old revision stays disabled; H015 is not resurrected
merely because it is off again now.

## Inline suppressions

Only directives accepted by the ordinary suppression reader count:

```blood
// urubu:ignore C001 - Keep protocol transitions together for review.
```

The directive must be a `//` comment with at least one known exact rule ID and
a nonempty reason. Block comments, comments inside strings or raw strings,
directives without a reason, and unknown rule IDs do not create H015 findings.

A directive is compared by file, rule and a stable target context:

* a target inside a function uses the function name;
* any other target uses the tokens on that target line;
* the old path is mapped through detected Git renames;
* counts are compared, so adding a second suppression for the same rule and
target is still visible.

Consequently, moving a directive to another line in the same function is not a
new suppression, while moving it to another function is. Changing the target's
code can change line-token context and therefore appear new; the function
context avoids that for function-level findings. Suppression lines are
reported at the current target line with column zero.

The source inventory is independent of both revisions' `project.exclude`
settings and includes tracked files even when the new policy excludes them.
Ordinary `diff` compares files present in the index; stage new files before
scanning. `review` also compares nonignored untracked Blood sources, including
a source hidden by a newly added exclusion, so the exclusion cannot hide its
own evidence. Staged review uses only index paths. H015 findings themselves
are not removed by the new exclusions or by an inline `H015` suppression.
Selection, ignore, minimum severity, baselines and the gate still apply.

## Configuration changes

The old `urubu.json` comes from the same snapshot as the historical source.
The current configuration is the root `urubu.json`, or the file selected by
`--config`. Thus a custom current file is compared with the historical root
`urubu.json`, not with a historical file at the custom path.

H015 parses both configurations with the normal policy parser. An invalid
historical configuration fails the comparison with exit 2 rather than
masquerading as a clean run. Configuration differences are interpreted
effectively:

| Change | H015 behavior |
| --- | --- |
| Rule changed to `off` | One finding for that rule. |
| Severity lowered, including removal of an override that lowers the built-in default | One finding for that rule. |
| Effective maximum raised, including removal of an override that raises the built-in default | One finding for that rule. |
| Rule re-enabled or severity/limit strengthened | Not reported. |
| New `project.exclude` pattern that excludes a source path in the current comparison scope | One finding at that path with symbol `project.exclude`. |
| New exclusion pattern matching no current source path | One finding at the configuration path with the pattern as symbol. |
| Removal of a boundary `from`/`forbid` pair | One finding per removed pair with symbol `from -> forbid`. |
| Removal of an `architecture.effect_boundaries` entry or pattern | One finding per removed trimmed entry with symbol `in kind pattern` (`kind` is `needs` or `fails`). See [effect boundaries](effects.md). |
| Removal of a provider boundary | One finding for each removed `from` and `forbid_provide` pattern pair. H021 separately compares Blood's own lint settings. |

The comparison uses the current built-in defaults for an omitted rule. In
particular, M001, M002, M003, M005, M006, M007, M008, M010, M011, H004, H006, H007, H024 and H025 are
opt-in (`off` unless selected, enabled in configuration, or requested by a
focused command), and H016 is informational. Removing an override that
enabled one of those opt-in rules is therefore a disabling; adding such an
override is stronger and is not reported. H015 itself defaults to warning.

A rule disabled in both revisions, or a rule changing from `off` to enabled,
does not produce a rule finding even if its configured maximum changed. An
exclusion that affects a path absent from the old tree is reported when that
path is in the current comparison scope (tracked for `diff`, plus nonignored
untracked sources for `review`, and index paths for `review --staged`). A
pattern that matches only paths already excluded by another pattern is
redundant and is not reported. Boundary pairs and `effect_boundaries` entries
(`in` glob and pattern) are compared lexically and exactly; rewriting an
equivalent boundary or effect boundary with a new glob can appear as a removed
entry.

## Scope, baselines and limits

Config findings use the configuration path (or `urubu.json` when absent);
exclude path findings use the affected source path. H015 is allowed through
the changed-path scope because a configuration change can affect an unchanged
file. It still requires a valid package/workspace identity and the same
comparison limits as H001-H003.

Baselines identify H015 entries by rule, path, symbol and occurrence. Inline
findings include the rule and stable target context in the symbol, so moving
the same suppression does not create a new baseline identity.

H015 is a lexical/configuration audit. It cannot prove that a suppression is
unnecessary, that an exclusion was not intentional, or that an equivalent
policy is expressed differently. An added exclusion that matches no current
source is reported from the configuration text alone. Review each finding
against the reason and the intended policy before changing code.
