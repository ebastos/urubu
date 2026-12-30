# Grouped reports

`--format grouped` writes a compact human report for people and agents.
`--format json-v2` writes the same cause-oriented model as JSON with
`schema_version: 2`. Both are read-only projections of the findings selected
by the command; neither changes analysis, policy, baseline filtering, the
gate, or exit status.

```sh
urubu review --base HEAD~1
urubu check . --format grouped --limit 20
urubu diff HEAD~1 --compare --format json-v2 --limit 50
```

`review` uses the grouped human format by default. An explicit `--format`
always wins, so `review --format human` retains the original flat text and
`review --format json` retains the v1 JSON contract. The default gate for
`review` remains `warning`.

## Grouping and ordering

A group combines evidence that names one cause at one known location. Findings
at the same path and line are first partitioned by exact symbol. A compiler
qualified name (for example `fixture.Box.run`) and a lexical name (`run` or
`Box.run`) may then share a group when one is a dot-qualified suffix of the
other and that pairing is unambiguous. Independent suffix pairs can merge at
the same location, while ambiguous partners and conflicting known columns
remain separate. Compiler-qualified and lexical names both remain visible as
`symbol` and aliases. Evidence is never merged by parsing message prose.

Groups are ordered by blocker status, then regression status, then severity,
then path, line, column, symbol and stable ID. Blockers are findings that meet
the configured gate before any output limit is applied. Regression status
covers H001-H003 and H008-H018; H004-H007 are historical measurements, not
regression markers. `evidence` keeps each contributing rule's severity,
message, measurements and change metadata.

Each group ID is `g-` plus a stable hash of path, canonical symbol and rule
set. Moving a line does not change the ID; changing path, symbol or rule set
does. Duplicate IDs within one report receive a deterministic numeric suffix.

## Gate, totals and `--limit`

`--limit N` keeps at most N groups in a grouped report. `N` must be an
unsigned 64-bit integer; zero means unlimited. The gate and all totals use the
complete filtered finding set before truncation:

- `total` and `total_groups` are all groups before limiting; `count` is the
  visible group count in `groups`.
- `total_findings` is all findings before grouping or limiting.
- `shown`, `shown_findings` are the groups and evidence rows in `groups`.
- `omitted`, `omitted_groups`, `omitted_findings` describe what was left out.
- `gate.blocking_findings` and `gate.blocking_groups` include all findings.
- `gate_reached` is the final gate decision, even when a blocking group is
  beyond the displayed limit.

The limit applies only to `grouped` and `json-v2` scans, plus the `impact` and
`similar` query commands. Supplying `--limit` (including `--limit 0`) with
`human`, JSON v1, SARIF, Markdown or HTML output is a usage error. Future
commands that reuse `Cli.limit` must apply the same "gate first, limit second"
rule.

## Provenance, coverage and scope

`provenance` identifies the evidence sources used by a rule: `compiler`,
`lexical`, `git` and `config`. Historical rules always include `git`; H004 is
Git-only. H002/H006/H007/H010/H016 use lexical and Git evidence. H011 combines
the compiler module graph, Git and architecture `config`; H015 combines lexical
suppressions, Git and policy `config`; H017/H018 read lexical package and
workspace manifests and Git, not compiler reports. The remaining compiler-backed historical rules
include compiler and Git evidence. H008-H018, including the H012-H018 contract
and policy-history identifiers, retain Git provenance, regression markers and
rule guidance even before a particular future rule is implemented.

`scope` records the command, root, revision, comparison/changed-only mode,
rule family, gate, selectors, policy overrides and whether a baseline was
used. `review` always compares and can report unchanged files, so its scope
has `compare: true` and `changed_only: false`. Ordinary `diff` keeps
`changed_only: true`. That setting describes ordinary file scoping; H*
comparison can still include unchanged locations when a relationship changes
elsewhere, such as an H003/H008 caller removal or an H011 module graph change.

`coverage` states whether compiler, lexical and Git evidence was used,
whether the scope is tracked-only, and which source paths are excluded.
Git-scoped `diff` and `hotspots` are tracked-only; working-tree review includes
nonignored untracked Blood sources but excludes hidden paths, manifests,
build output, vendor directories and symlinks from ordinary lexical indexing.
Manifest exclusion is only an indexing limitation: H017/H018 read package and
workspace manifests directly, including the staged snapshot for `review --staged`.
`review --staged` is otherwise limited to the stage-zero index, so unstaged
and untracked files are excluded. When `--read-only-store` is passed on a
live scan, `coverage.read_only_store` is `true`, `coverage.notes` includes
`"read-only Blood store"`, and the grouped human header notes
`; read-only Blood store`. Coverage notes are limitations, not proof that the
change is safe.

## Changes and related locations

Where the analysis has real values, `before` and `after` carry numeric
endpoints. H001 records old/new complexity, H002 and H010 record redundant
copy counts, H006 records physical line counts, H007 records public
declaration counts, and H009 records zero (new definition) to the measured
complexity. State transitions use `before_state` and `after_state`: H003 is
`reachable` or `absent` to `unreachable`; H008 is
`production-reachable` to `test-only`; H009 also records `absent` to `added`;
H016 records `identical` to `divergent`. H012-H018 retain their rule ID,
provenance, guidance and any available numeric measurements in grouped
evidence; Urubu does not invent state transitions those analyses do not
measure.

`related` contains structured locations with `path`, `line`, `column`,
`symbol` and `kind`. Clone findings point to `clone-origin` (R001-R004) or
`clone-related` (H010/H016) locations. Dead-chain members use
`dead-chain-member`. Coordinates follow the ordinary convention: zero means
unknown. H010/H016 retain their concrete related locations in v1 messages as
well, so v1 consumers lose no evidence. Grouped metadata is never parsed back
from those messages.

## JSON v1 remains stable

`--format json` is still schema version 1 with exactly `schema_version`,
`count` and `findings`, and each finding has exactly `rule`, `path`, `line`,
`column`, `symbol`, `message`, `severity`, `actual` and `limit`. Optional
`related`, `before`, `after`, `before_state` and `after_state` fields are
projected away. A zero coordinate or limit keeps its v1 meaning. Diagnostics
stay on stderr and exit codes stay 0 (below gate), 1 (gate reached) and 2
(usage or analysis error). Grouped reports must be treated as incomplete if
the JSON is malformed or the compiler analysis failed.

Grouped reports contain source paths, symbols, messages and related locations.
Review them before sharing. Urubu does not run the target application or its
tests, and a grouped report is review evidence rather than a correctness
proof.