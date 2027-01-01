# Urubu: product contract

Urubu measures maintainability in Blood projects. It is a local command-line
analyzer, not a compiler, formatter, refactoring agent or hosted service.
It must not execute the analyzed application or send its source to a service.
No composite quality score. Every diagnostic needs an actionable reason.

## Data flow

1. Resolve the package or workspace root and read optional `urubu.json`.
2. Request structured compiler evidence. For Blood 0.0.30 use `blood --json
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

`urubu check [PATH]` is the default scan. Focused commands include `dead`,
`complexity`, `duplicates`, `architecture`, `smells`, `hotspots` and `stats`.
`rules` and `explain ID` describe implemented checks. `doctor` verifies
dependencies. `init` preserves existing configuration. `baseline create`
records existing debt. `diff REF` scopes ordinary checks to changed tracked
files. Add `--compare` for historical checks.

`review` reports regressions against HEAD or `--base REV`, including nonignored
untracked sources. Changes to callers can affect unchanged definitions.
`--staged` evaluates the index in isolation. A working-tree review can
`--save FILE` for later `verify FILE`. Saved snapshots use `schema_version` 2
with optional validated `base_cache` evidence keyed by `blood --version` and
`base.tree`, while `verify` retains backward compatibility with
`schema_version` 1 snapshots. Verification compares stable identities
against the pinned base and rejects drift in policy, baseline, suppressions
or source coverage. `impact SYMBOL [--kind calls|types|traits|impls|all]` and
`impact --changed-since REV` trace callers and references (change mode targets
only changed definitions plus new/untracked files, reporting `scope.edges` as
`"mixed"` when both function and non-function targets changed). `similar` finds token
matches for one symbol or files changed since a revision. Both queries
report bounds and leave target execution to the caller. `--read-only-store`
forwards Blood's `--read-only-store` flag on live scan and query commands,
records the mode in grouped/impact coverage metadata, and fails closed with
exit 2 if Blood refuses a missing or stale store. It is rejected on
`review --staged`, `verify` and non-scan/non-query commands.

Exit 0 means the result is below the gate. Exit 1 means the gate was reached.
Exit 2 indicates invalid usage, invalid configuration or analysis failure.
Ordinary checks default to error, review to warning, and verification to
the saved gate. `--fail-on never` never masks a failed scan.
Use `--select` and `--ignore` with IDs or family prefixes, `--severity` for
minimum displayed severity and `--config` / `--baseline` for explicit files.
CLI settings take precedence over project settings, then built-in defaults.

`review` defaults to grouped text. JSON v2 groups related evidence and
reports provenance, coverage, gate status and totals. Apply `--limit` after
gating. Human text, SARIF and flat JSON v1 remain available. The `report`
alias, Markdown and standalone HTML are deprecated. The legacy `--no-color`
option stays accepted. `--output PATH` writes a new file.

Scan JSON v1 has numeric schema_version and a findings array. Each finding has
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
| C008 | Combined `needs` and `fails` surface > 5; opt-in finding, retained in stats. |
| R001–R002 | Exact and identifier-normalized token clones; skip comments, preserve literals, enforce minimum size and avoid duplicate reports. |
| R003–R005 | Identical bodies, approximate clones and repeated expressions require separate evidence and overlap handling. |
| A001–A003 | Module cycles, outgoing calls > 15, incoming calls > 25. |
| A004–A007 | Coupling, forbidden dependency edges, depth and disconnected modules from a complete graph. |
| A008 | Forbidden effect or failure requirement against configured `architecture.effect_boundaries`, including `std.sys.Host` subsumption. |
| A009 | Explicit local provider against `architecture.provider_boundaries`; H011 tracks new violations and H015 removed restrictions. |
| M001–M004 | Forwarders, long files, large modules, public API size; avoid treating public libraries as applications. |
| M005–M009 | Low-value abstractions, fragmentation, commented code, TODO/FIXME and nested decisions are suggestions, not proofs. |
| M010 | Opt-in hint for a discarded stdout write result immediately before a successful exit in main. |
| M011 | Opt-in hint for a module whose definitions are mostly thin wrappers: at least 8 definitions, at least 60% matching the M001 one-callee wrapper predicate. |
| H001–H008 | Compare like-for-like revisions for complexity, duplication, new dead or test-only code, churn, churn combined with complexity, size and public API growth. |
| H009 | Identify new functions exceeding the configured C001 complexity limit. |
| H010, H016 | Find growth in normalized copies beyond exact duplication and divergence among formerly identical functions. |
| H011 | Report newly forbidden dependencies, newly introduced dependency cycles and newly introduced forbidden effect/failure requirements. |
| H012–H014, H017–H018 | Compare validated revisions for public signature changes, widened needs/fails sets, removed public API, added package capabilities and added dependency/grant authority and rerouted grant chains; share compiler reports and skip ambiguous identities and non-widening edits other than root Grant `via` reroutes. H017/H018 need manifests only. |
| H015 | Compare inline suppressions and effective policy (including removed boundaries and effect boundaries) so deliberate weakening is visible even when new exclusions would hide it. |
| H019, H023 | Match public types, traits and services by unambiguous compiler identities; compare declaration tokens, not implementation bodies; @sealed changes are contract changes. |
| H020 | Detect newly added explicit unsafe providers independently of declared effects. |
| H021, H022, H024, H025 | Compare lint exemptions, native configuration and opt-in pin inconsistencies, including CI/release workflow pin drift (with no project pin, the expectation becomes the first lexicographically sorted unique workflow pin), without executing target code. Exact metadata-only selections must never dispatch the compiler. |

## Policy and regression tests

Configuration examples: `{"rules":{"C001":{"max":12,"severity":"warning"},"M008":"off"}}`
and `{"project":{"exclude":["generated/**"]}}`. Explicit suppressions should
name a rule and provide a reason. Fingerprint by rule, relative file and
stable symbol or source context, not absolute line number. An unchanged
issue moving down a file stays suppressed; a worsening metric resurfaces.

C008, M001, M002, M003, M005, M006, M007, M008, M010, M011, H004, H006 and H007 are opt-in
findings, enabled by `--select`, a non-off `rules` entry, or a focused family
command. Stats retains measurements for C008, M002, M003, H004, H006 and H007 even
when those findings are not enabled; churn and growth still require their
normal requests.

Test zero findings, threshold equality, cross-file clones, library vs. binary,
malformed compiler data, paths containing spaces, invalid configuration,
escaping and failing CI gates. Check repeatability across runs. Exercise
Urubu itself, a separate library and a larger workspace. Keep the compiler
adapter replaceable. Prefer bounded passes over repeated per-symbol processes
or quadratic file comparisons; record real scale limits rather than guessing.
