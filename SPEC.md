# Urubu: product contract

Urubu measures maintainability in Blood projects. It is a local command-line
analyzer, not a compiler, formatter, refactoring agent or hosted service.
It must not execute the analyzed application or send its source to a service.
No composite quality score. Every diagnostic needs an actionable reason.

## Data flow

1. Resolve the package or workspace root and read optional `urubu.json`.
2. Request structured compiler evidence. For Blood 0.0.25 use `blood --json
   lint --dead` for reachability and `blood --json map --outline` for definition
   metrics. Ranked hotspots are not a complete inventory. Account for query
   limits, skipped files, incompatible shapes and compiler exit codes.
3. Supplement compiler facts with lexical and Git evidence. Ignore build
   output, VCS metadata and compiler stores. Never follow directory symlink loops.
4. Normalize evidence into project-relative findings. Unknown coordinates
   use zero internally. A positive limit marks a threshold candidate: only
   actual > configured limit is a violation. Do not confuse a candidate with
   a reported issue. Normalized metrics are not compiler diagnostics.
5. Apply configuration, deliberate suppressions, scope and baseline. Order
   results deterministically. Render or return a diagnostic on failure.

## CLI contract

`urubu check [PATH]` is the default scan. Focused commands: `dead`,
`complexity`, `duplicates`, `architecture`, `smells`, `hotspots`, `stats`.
`check` supports human, JSON, SARIF, Markdown and self-contained HTML;
`--output PATH` redirects the report. `report` is a deprecated alias for
`check`, and Markdown and self-contained HTML are deprecated formats; all
remain functional during the transition. Prefer human, JSON or SARIF for new
integrations. The legacy `--no-color` flag remains accepted but is hidden from
help. `rules` and `explain ID` describe implemented checks. `doctor` verifies
dependencies. `init` must not overwrite configuration. `baseline create`
records existing debt. `diff REF` scopes review to changes; changed files
alone are not evidence of metric regression.

Exit 0: completed below the gate. Exit 1: completed with findings meeting
the gate. Exit 2: invalid invocation, configuration or analysis failure.
Default gate: error. `--fail-on never` never masks a failed scan.
Use `--select` and `--ignore` with IDs or family prefixes, `--severity` for
minimum displayed severity and `--config` / `--baseline` for explicit files.
CLI settings take precedence over project settings, then built-in defaults.

JSON v1 has numeric schema_version and a findings array. Each finding has
rule, severity, path, line, column, symbol, message, actual and limit.
Use exact integer metrics; do not fabricate coordinates. Escape untrusted
source names for each output format. Never mix progress logs with JSON.

## Rule catalogue and acceptance criteria

These are design targets. Only advertise rules that have executable tests
and real evidence. A missing fact is not zero.

| ID | Evidence and decision |
| --- | --- |
| D001 | Compiler-unreachable definition; never infer from caller count alone. |
| D002 | Test-only reachability, informational; protect external library APIs. |
| D003–D006 | Group unreachable chains, orphan modules, unwired exports and unused dependencies only when graph scope is known. |
| C001 | Compiler cyclomatic complexity > 10. |
| C002 | Cognitive cost > 15; document branch and nesting weights. |
| C003–C005 | Nesting > 4, function lines > 60, parameters > 6. |
| C006–C007 | Expressions > 100; branch count > 8. |
| R001–R002 | Exact and identifier-normalized token clones; skip comments, preserve literals, enforce minimum size and avoid duplicate reports. |
| R003–R005 | Identical bodies, approximate clones and repeated expressions require separate evidence and overlap handling. |
| A001–A003 | Module cycles, outgoing calls > 15, incoming calls > 25. |
| A004–A007 | Coupling, forbidden dependency edges, depth and disconnected modules from a complete graph. |
| M001–M004 | Forwarders, long files, large modules, public API size; avoid treating public libraries as applications. |
| M005–M009 | Low-value abstractions, fragmentation, commented code, TODO/FIXME and nested decisions are suggestions, not proofs. |
| H001–H008 | Compare like-for-like revisions for complexity, duplication, new dead or test-only code, churn, churn combined with complexity, size and public API growth. |
| H012–H014, H017 | Compare validated revisions for public signature changes, widened needs/fails sets, removed public API and added manifest capabilities; share compiler reports and skip ambiguous identities and non-widening edits. H017 needs manifests only. |
| H015 | Compare inline suppressions and effective policy so deliberate weakening is visible even when new exclusions would hide it. |

## Policy and regression tests

Configuration examples: `{"rules":{"C001":{"max":12,"severity":"warning"},"M008":"off"}}`
and `{"project":{"exclude":["generated/**"]}}`. Explicit suppressions should
name a rule and provide a reason. Fingerprint by rule, relative file and
stable symbol or source context, not absolute line number. An unchanged
issue moving down a file stays suppressed; a worsening metric resurfaces.

M001, M002, M003, M005, M006, M007, M008, H004, H006 and H007 are opt-in
findings, enabled by `--select`, a non-off `rules` entry, or a focused family
command. Stats retains measurements for M002, M003, H004, H006 and H007 even
when those findings are not enabled; churn and growth still require their
normal requests.

Test zero findings, threshold equality, cross-file clones, library vs. binary,
malformed compiler data, paths containing spaces, invalid configuration,
escaping and failing CI gates. Check repeatability across runs. Exercise
Urubu itself, a separate library and a larger workspace. Keep the compiler
adapter replaceable. Prefer bounded passes over repeated per-symbol processes
or quadratic file comparisons; record real scale limits rather than guessing.
