# Urubu 0.7.0 rule guide

`urubu rules` lists the 64 implemented checks. Numeric limits below are
defaults, not universal quality standards. A finding is a review prompt, not
proof that it is safe to remove or merge code.

## Opt-in findings

C008, M001, M002, M003, M005, M006, M007, M008, M010, M011, H004, H006, H007, H024 and H025 are opt-in:
they produce findings only when named by `--select` (an ID or family prefix),
given a non-`off` `rules` entry in `urubu.json`, or requested by a focused
family command. `--ignore` wins over all three. An explicit selection still
overrides a configured `off`, matching the behavior of other rules. Focused
commands request their family's opt-in rules unless configured off or
ignored; `--select` narrows the request.

C008, M002, M003, H004, H006 and H007 are measurement rules. Stats retains their
measurements even when their findings are not enabled. C008, M002 and M003 are
always collected. H004/H005 churn is collected for `hotspots` without a
revision, or when H004 or H005 is selected or configured; H006/H007 growth
is collected when a revision is supplied and the command is `stats`, or
when either rule is requested.
Other opt-in rules appear in stats only when selected or enabled. Stats
rows are measurements, not violations, and never reach the findings gate.

## Reachability

| Rule | Evidence | Response |
| --- | --- | --- |
| D001 | Compiler reports unreachable definition. In a package without an explicit entry, also require a private binding with zero sharers. | Verify runtime hooks and package entry points before deleting. |
| D002 | Test-only definition in an executable package. | Move fixtures to tests or check missing production wiring. |
| D003 | Two or more dead functions connected by direct caller evidence. | Review the group together, including cycles and shared helpers. |
| D004 | Every production definition in a non-entry module is dead and the module contains a function. | Check whether a refactor disconnected the module. |
| D005 | Explicitly public executable function is dead or reached only by tests. | Verify intended callers and contracts. |
| D006 | No observed use of a direct local workspace dependency. | Review the manifest and potential implicit uses before removal. |

Blood can report an entire library as test-only because its consumers
are outside the project. Urubu deliberately favors missing an unused export
over falsely recommending removal. It finds the nearest package manifest
and checks for an explicit entry. It does not infer external use from a
zero caller count.

D003 through D005 require a standalone executable with an explicit entry.
D003 queries direct callers in batches of up to 64 and groups connected
functions only if both endpoints are dead. Self-calls alone do not count.
D004 can fire on modules with outgoing edges. D005 excludes foreign exports.

D006 checks executable workspace members against local libraries. Evidence
includes compiler package metadata, edges and source references, including
tests. It targets simple libraries with top-level functions in one namespace
and disjoint source roots. Aliases, remote packages, extensions, traits and
ambiguous receivers are deliberately not treated as proof of non-use.

## Complexity

| Rule | Trigger | What it measures |
| --- | --- | --- |
| C001 | >10 | Compiler cyclomatic complexity. |
| C002 | >15 | Lexical cognitive cost: each if, while, loop, match, for or catch adds one plus nesting. Each logical AND, OR and standalone else adds one. |
| C003 | >4 | Maximum nesting of decision blocks, not every brace. |
| C004 | >60 | Physical lines from fn through the closing brace, inclusive. |
| C005 | >6 | Parameters, not commas in nested types. |
| C006 | >100 | Compiler expression count for the function. |
| C007 | >8 | Decisions, standalone else branches and match arms. |
| C008 | >5 | Combined count of compiler signature `needs` and `fails` entries. Opt-in finding; measurement remains in stats. |

C002 through C005 and C007 are token-based estimates. They are not a
second Blood parser. Complex expressions in conditions, generated functions
and unusual signatures can produce different results from a semantic pass.
Look for independent responsibilities, not a way to move one branch below
the threshold.

## Duplication

| Rule | Trigger |
| --- | --- |
| R001 | Identical token sequences across whole function bodies, at least 50 tokens. |
| R002 | Same as R001 after numbering identifiers by first use. Repeated references must agree; literals are preserved. |
| R003 | Exact nontrivial short bodies from 15 tokens through the smaller of 49 and the R001 maximum. Simple stubs and plain forwarding calls do not qualify. |
| R004 | At least 90% Dice similarity between multisets of five-token sequences, for bodies of 80 to 16,384 tokens. |
| R005 | More than two identical, nonoverlapping call expressions of 12 to 96 tokens in one function. |

Exact matches take precedence over renamed matches, then approximate
matches. R004 tests at most four candidates, using two recent pages of up
to 262,144 sequence hashes each. It can miss distant or edited clones.
R005 skips blocks and does not resolve generic dispatch or function purity.
Its symbol includes a token fingerprint so distinct calls do not share a
baseline. Never cache or remove a repeated call without checking side effects.

## Architecture

| Rule | Trigger |
| --- | --- |
| A001 | Compiler-reported cycle of two or more modules. |
| A002 | More than 15 callees of a function. |
| A003 | More than 25 callers of a function. High fan-in can indicate a useful shared abstraction. |
| A004 | More than 10 distinct outgoing module dependencies. Repeated references do not increase this number. |
| A005 | Directed edge matching an explicit architecture boundary. Off without a matching boundary. |
| A006 | Longest acyclic dependency chain exceeds six modules including the origin. Cyclic vertices are excluded. |
| A007 | Module with no incoming or outgoing dependency in a multi-module executable. Not inferred across workspaces or libraries. |
| A008 | Function `needs` or `fails` entry matching an explicit `architecture.effect_boundaries` rule. `std.sys.Host` subsumes its 13 `std.sys.*` services for `forbid_needs`. Off without a matching boundary. |
| A009 | Forbidden explicit provider. Configured provider boundaries match source directories and dotted names. |

The graph comes from the complete outline and dependency query, not a ranked
hotspot list. A skipped definition or a saturated one-million-edge query is
an analysis failure. Module diagnostics use a directory rather than an
invented source line. For A005, invert the dependency or move shared types
to a module that both layers may import.

## Maintainability

| Rule | Trigger |
| --- | --- |
| M001 | Compiler wrapper candidate with exactly one callee. Opt-in. |
| M002 | File exceeds 500 physical lines. Opt-in finding; measurement remains in stats. |
| M003 | Module exceeds 100 compiler definitions. Opt-in finding; measurement remains in stats. |
| M004 | More than 50 outline signatures beginning with explicit pub. Modules with no such signature have no M004 stats row. |
| M005 | Explicit private numeric helper, one caller, zero callees, complexity one and a single expression with one to three arithmetic operations. Opt-in. |
| M006 | More than 12 tiny non-public functions and at least 75% of functions are tiny non-public helpers. Tiny means 1 to 12 body tokens, no branches, at most three body lines. Opt-in. |
| M007 | Consecutive standalone comments resembling statements, including an assignment. Documentation and fenced examples are skipped. Opt-in. |
| M008 | Uppercase TODO or FIXME word inside a comment. Opt-in. |
| M009 | An if contains only another if, neither has an else and both guards are simple. Consider combining parenthesized predicates with short-circuit AND. |
| M010 | Discarded stdout write followed by success. Opt-in. Only direct discarded try expressions in main. |
| M011 | Module has at least 8 definitions and at least 60% of them are thin wrappers (the M001 predicate). Opt-in. |

Inspect whether a wrapper protects an API boundary and whether small helpers
carry meaningful names. Do not flatten functions solely to satisfy a metric.
M011 reuses the M001 wrapper predicate at module granularity with fixed
thresholds; one finding per qualifying module, reported at its lowest
definition file.
M005 checks three to seven compiler expressions and skips annotations,
generics, mutation, effect boundaries and dead or test-only helpers. M009
skips calls and pattern bindings; it is not a second depth threshold.

## Git history

| Rule | Trigger | Scope |
| --- | --- | --- |
| H001 | Complexity increases by more than three points. | Matched file and qualified function, including detected Git renames. The maximum applies to the increase, not final complexity. |
| H002 | A whole-body exact clone group gains redundant copies. | Compare tracked source inventories at the R001 threshold. Count added copies once per group, even when a new copy sorts first. |
| H003 | Newly unreachable executable definition. | Compare compiler reachability against the old tree, including tracked definitions in unchanged files. |
| H004 | More than 10 touches to the same tracked path. Opt-in finding; measurement remains in stats. | Last 100 non-merge commits in scope, without following renames. |
| H005 | Touches times peak current function complexity exceeds 100. | Same history, when a compiler metric is available. |
| H006 | Net growth exceeds 100 physical lines. Opt-in finding; measurement remains in stats. | Current tracked file compared with one revision, with rename detection. |
| H007 | Net growth exceeds five explicitly public declarations. Opt-in finding; measurement remains in stats. | Lexical pub fn, struct, enum, const, type, trait and effect declarations. |
| H012 | An explicitly public function signature changed. | Parameters, `mut`/`move` ownership, result, generics and contract clauses; formatting-only edits are ignored. |
| H013 | A `needs` or `fails` set is a strict superset of its prior set. | Public and private functions, matched by path and qualified name with Git rename mapping. Replacement or narrowing is not widening. |
| H014 | An explicitly public declaration was removed or made non-public. | Declaration name and kind across the project, so moves are not removals. Public fields and variants are outside the outline. |
| H017 | Effective package `caps` or `test_caps` authority grew. | Omitted `caps` is unrestricted; omitted `test_caps` adds none. Dependency caps, grants and FFI grants are not evaluated (H018). |
| H018 | Effective dependency or grant authority grew, or a root Grant `via` chain was rerouted. | `Dep.caps` omitted/empty grants none; test authority is `deps` union `test_deps`. Tracks `allow_ffi` and `allow_callbacks` on dependencies and root grants; root Grant `via` changes are reroutes (order matters), while source-only changes, dependency ordering, `Ffi` declarations, and grant removal or narrowing without a reroute are not findings. |
| H019 | Public struct or enum contract changed. | Default-only edits and defaulted additions are informational. Other changes warn. Adding or removing @sealed warns. |
| H020 | New explicit std.Unsafe provider. | Compare counts per enclosing name and file, following Git renames. H011 takes precedence for forbidden sites. |
| H021 | Blood lint policy weakened. | New allow or affine exceptions, or a disabled lexicon, cache_keys or blood_repo flag. |
| H022 | Native configuration changed. | Compare Ffi fields, including archives, symbols and linker configuration. No downloads. |
| H023 | Public trait or service contract changed. | Compare operation declarations without default implementation bodies. Adding or removing @sealed warns. |
| H024 | Conflicting toolchain pins introduced. | Opt-in. Compare manifests and root .blood-version, not CI files. |
| H025 | New Blood toolchain pin drift in CI/release workflows. | Opt-in. Lexical scan of tracked direct-child .github/workflows/*.yml and *.yaml files against the manifest/.blood-version pin. Pre-existing drift is not a finding. With no project pin, the expectation becomes the first lexicographically sorted unique workflow pin, so workflows must agree with each other. |
| H015 | A new inline suppression or a relaxed policy. | Compare exact reasoned ignore directives and effective urubu.json settings, exclusions, boundaries and effect boundaries with one revision. |
| H008 | Definition reachable from production in the old tree is reachable only from tests now. | Both compiler reachability inventories, restricted to explicit executables. Added, ambiguous and library definitions are omitted. |
| H009 | A newly added function's cyclomatic complexity exceeds the configured C001 maximum. | Match tracked paths and qualified names. Skip existing names, same-name definitions at another path, duplicate current symbols and missing C001 thresholds. |
| H011 | Newly introduced forbidden dependency, dependency cycle or forbidden effect/provider under the same policy. | Compare validated old/current compiler module graphs and outline definitions. Existing edges, canonical cycles or forbidden effects (including narrowing `std.sys.Host` to a subsumed service) are not new; exclusions apply to every endpoint/member and definition module/file. |
| H010 | A normalized clone group gains redundant copies beyond exact H002 growth. | Compare the H002 source inventory; identifiers are numbered by first use, exact growth is subtracted, and ambiguous identities are skipped. |
| H016 | Previously identical routines now differ but retain at least 70% five-token Dice similarity. | Informational. Bounded matching with concrete related locations; ambiguous identities are skipped. |

Use `hotspots` for churn and `diff REV --select H006,H007` for growth
findings, or enable them in configuration. A normal check does not require
Git. Use `diff REV --compare` or explicitly select H001, H002, H003, H008,
H009, H010, H011, H012, H013, H014, H015, H016, H017-H025 with a revision. H002 measures
max(group size minus one, zero), not a count of R001 messages. H001 skips added
and ambiguous symbols rather than assuming zero prior complexity. H008 requires
a prior outline definition in an explicit executable and absence from both the
old dead and test-only inventories; a prior test-only or dead definition is
not a production-reachability regression. H003 and H008 can report a definition
in an unchanged file when its last production caller is removed elsewhere.
H009 complements H001: equality with the C001 limit passes, and only functions
absent from the historical definition inventory are candidates. A qualified
name is path-scoped, so a rename to a new symbol can look new even though a
same-name file move cannot. H009 uses the C001 maximum and has no independent
max setting; its severity can be configured. H011 uses compiler module names,
checks `architecture.effect_boundaries` against validated outline definitions
(treating `std.sys.Host` in the base as already covering its 13 subsumed
services), canonicalizes cycle membership and never reports absolute or
parent-traversing paths. H010 and H016 use the same source inventory as H002; H016 is an
informational heuristic. H012/H013/H014 reuse the validated compiler
inventories captured once for the scan and once for the historical tree;
H017 and H018 read both manifests without requiring compiler evidence. These checks
do not infer semantic equivalence. See [contract checks](contracts.md) for
matching, capability and precondition details.

H015 audits deliberate exceptions rather than source quality. It reports new
reasoned `urubu:ignore` directives, rules changed to `off`, lower effective
severity, raised effective limits, newly excluded source paths (including
paths hidden by that exclusion), exclusion patterns with no current source,
removed architecture boundary edges, and removed `architecture.effect_boundaries`
entries or patterns. Inline directives are read from
lexer comments only, so text in strings is ignored. A suppression keeps its
identity across line movement within the same function and across Git renames;
moving it to another function or adding another suppression counts as new.
H015 findings bypass the new exclusions and inline suppressions, but still
honour rule selection, `--severity`, baselines and the gate. H015 cannot be
removed from `diff --compare` or `review` by a current `off` setting when it
was enabled in the old revision, and its findings keep at least warning
severity when the current policy tries to lower it to `info`. A previously
disabled H015 stays disabled; explicit `--ignore` and `--select` still
control the audit. See [policy-history.md](policy-history.md) for the
comparison details.

### Comparison limits

Use Git 2.45+ with the requested objects already local. Urubu reads regular
files from one tree under the project root. Historical comparisons disable
configured clean and process filters for their worktree diffs. Use a trusted
local toolchain and Git configuration. Comparison does not require a checkout.

Source roots, package names and executable versus library status must match.
Use explicit, unchanged workspace member directories. Ordinary comparison
snapshots refuse historical symlinks, submodules, unsafe paths, remote
dependency declarations and unsupported native build instructions;
metadata-only materialization accepts remote source declarations without
fetching, and enforces the same 256 KiB manifest limit. Only Blood source,
manifests, package
locks, Blood lint configuration, root `.blood-version`, `urubu.json` and —
when H025 is selected — direct-child CI workflow files are reconstructed.
Limits: 4,096 inputs, 4 MiB per input, 64 MiB combined, 256 KiB per manifest
and an 8 MiB Git listing. H002 alone does not validate historical types.
H011 retains only graph data from reports that passed the same validation as
ordinary findings; skipped or malformed reports are an analysis error.
H012-H014 require valid compiler reports for both revisions and share the
same validated reports as the scan; H017 and H018 require only the two manifests.
H012-H014 do not infer semantics from failed or partial evidence. Unsupported
evidence is an analysis error, not a clean result.

### Review command

`urubu review [PATH] [--base REV]` runs only the enabled historical regression
rules (the same H001-H003 and H008-H025 family as `diff --compare`) against one base
revision, defaulting to `HEAD`. It has a warning gate by default and never
includes ordinary findings or H004-H007 growth metrics. Explicit `--select`
and policy exclusions narrow the plan; an empty plan is an error, not a clean
review. The H015 self-audit is the exception to a current `H015: off` or
`H015: info` setting when H015 was enabled in the base revision; it remains
subject to `--ignore`, `--select`, minimum severity, baselines and the gate.
`--fail-on` overrides the warning gate, and `--base` is valid only for this
command.

Review compares tracked files plus nonignored untracked Blood source files.
The untracked set comes from Git's `--others --exclude-standard` listing and
is intersected with Urubu's ordinary lexical inventory, so ignored files,
symlinks, manifests, hidden paths and build output are not analyzed. Ordinary
`diff` and `check --changed-since` retain their tracked-only scope. Review
never stages files and does not run the target application.

## Staged review scope

Staged review applies the same H015 self-audit. The old H015 enablement comes
from the base tree in the original repository; the current policy and source
paths come from the index snapshot. Unstaged and untracked files are not part
of that audit, and no Git command is run in the temporary snapshot.


`review --staged` uses the same `historical_ids()` regression family and review
gates as working-tree review, but its current inventory comes from the
stage-zero Git index. Sources, suppression comments, the root `urubu.json` and
compiler graph evidence are read from one private temporary snapshot; unstaged
and untracked files are excluded. `--base` is resolved once in the original
repository. H011 uses the validated graph captured from that staged snapshot,
not a graph reconstructed from formatted findings. Staged review reports a
configuration, Git, compiler, validation or cleanup failure instead of a clean
result.

## Saved review verification

`review --save FILE` records the immutable base tree, enabled historical rules,
configuration, baseline, source coverage and suppression anchors. `verify`
reuses that exact scope and reports resolved, improved, unchanged, introduced
and worsened findings. Identity is rule, path and symbol, so line movement does
not make a finding new. Policy, baseline, coverage or suppression drift, and
severity/limit changes that would look like fixes, are errors rather than a
clean comparison. This includes H015 policy history: verify rechecks the
recorded configuration path and text, so an added suppression, relaxed rule or
new exclusion cannot be presented as a resolved finding.

### Grouped evidence

`review` defaults to `--format grouped`; `--format json` remains the stable v1
contract and `--format json-v2` exposes the grouped model. Groups combine
unambiguous same-location evidence without parsing messages, order blockers
and regressions first, and keep full gate totals when `--limit` truncates the
display. `--limit` is accepted only for `grouped`/`json-v2` scans and for the
`impact` and `similar` query commands; other formats reject it.

Grouped coverage distinguishes the current scope: working-tree `review` covers
tracked files plus nonignored untracked Blood sources, `review --staged` covers
only the stage-zero index, and Git-scoped `diff`/`hotspots` cover tracked paths
only. Coverage notes describe these limits rather than claiming a clean or
complete result.

Historical findings carry structured `before`/`after` values where meaningful:
H001/H009 complexity endpoints, H002/H010 redundant-copy counts, H006/H007
line/export counts, plus state transitions for H003/H008/H016. H012-H025 keep
their identifiers, regression markers, provenance and rule guidance in the
grouped model. H010 and H016 also expose related clone locations; D003 exposes
dead-chain member locations and R001-R004 expose clone origins. See
[grouped reports](grouped.md) for field and omission semantics.
