# Urubu 0.1.0 rule guide

`urubu rules` lists the 31 implemented checks. Numeric limits below are
defaults, not universal quality standards. A finding is a review prompt, not
proof that it is safe to remove or merge code.

## Reachability

| Rule | Evidence | Response |
| --- | --- | --- |
| D001 | Compiler reports unreachable definition. In a package without an explicit entry, also require a private binding with zero sharers. | Verify runtime hooks and package entry points before deleting. |
| D002 | Test-only definition in an executable package. | Move fixtures to tests or check missing production wiring. |

Blood 0.0.25 can report an entire library as test-only because its consumers
are outside the project. Urubu deliberately favors missing an unused export
over falsely recommending removal. It finds the nearest package manifest
and checks for an explicit entry. It does not infer external use from a
zero caller count.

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

The graph comes from the complete outline and dependency query, not a ranked
hotspot list. A skipped definition or a saturated one-million-edge query is
an analysis failure. Module diagnostics use a directory rather than an
invented source line. For A005, invert the dependency or move shared types
to a module that both layers may import.

## Maintainability

| Rule | Trigger |
| --- | --- |
| M001 | Compiler wrapper candidate with exactly one callee. |
| M002 | File exceeds 500 physical lines. |
| M003 | Module exceeds 100 compiler definitions. |
| M004 | More than 50 outline signatures beginning with explicit pub. Modules with no such signature have no M004 stats row. |
| M006 | More than 12 tiny non-public functions and at least 75% of functions are tiny non-public helpers. Tiny means 1 to 12 body tokens, no branches, at most three body lines. |
| M007 | Consecutive standalone comments resembling statements, including an assignment. Documentation and fenced examples are skipped. |
| M008 | Uppercase TODO or FIXME word inside a comment. |

Inspect whether a wrapper protects an API boundary and whether small helpers
carry meaningful names. Do not flatten functions solely to satisfy a metric.

## Git history

| Rule | Trigger | Scope |
| --- | --- | --- |
| H004 | More than 10 touches to the same tracked path. | Last 100 non-merge commits in scope, without following renames. |
| H005 | Touches times peak current function complexity exceeds 100. | Same history, when a compiler metric is available. |
| H006 | Net growth exceeds 100 physical lines. | Current tracked file compared with one revision, with rename detection. |
| H007 | Net growth exceeds five explicitly public declarations. | Lexical pub fn, struct, enum, const, type, trait and effect declarations. |

Use `hotspots` for churn and `diff REV` for growth. A normal check does not
require Git. Baselines handle new or worse reported findings; Urubu does not
check out or recompile old revisions, infer semantic equivalence or recover
missing history in a shallow clone.
