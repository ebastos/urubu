# Advanced rule implementation plan

This is the pre-implementation design for the ten remaining IDs in SPEC.md.
The current rule guide is the user contract. Preserve the v1 Finding format,
ordinary offline scans, exclusive file creation and exit codes 0/1/2.

## Evidence and ownership

Reuse the typed outline, lint reachability report and source token stream.
Join on exact relative path and qualified symbol, not a short name, line
number or a private binding string across different compiler commands.
Reject malformed reports; omit ambiguous candidates, not whole-project
evidence failures. Apply the same exclusions on both sides of a comparison.
Keep heuristics informational. Never suggest that a deletion is proven safe.

## Reachability and dependencies

* **D003, unreachable chains.** In an executable, batch direct caller queries
  for dead functions with sharers. Use file-qualified names for private
  targets. Validate single and multi-target replies including completeness.
  Restrict edges to verified lint-dead functions. Group weakly connected
  components iteratively; emit one stable diagnostic per component of at
  least two functions. Test cycles, isolated nodes, same-name privates,
  missing targets and a production caller. Counts alone are not edges.
* **D004, orphan modules.** Group all production definitions by module.
  Require a non-entry module with a function and every definition in the
  dead set. Reject mixed, test-only and unknown rows. Test a wholly dead
  module with outgoing edges and a partially live one. Unlike A007 this
  is a reachability check, not a degree check.
* **D005, unwired exports.** Intersect explicit pub fn signatures with
  executable-only dead and test-only evidence. Distinguish the two statuses.
  Guard foreign exports, roots, libraries and ambiguous workspace ownership.
  Test public, implicit, private, exported and externally consumed functions.
* **D006, unobserved direct dependencies.** First demonstrate an unused
  direct dependency of an executable workspace member using a real fixture.
  Use compiler package metadata for workspace membership, not a standalone
  path dependency (unsupported by Blood). Resolve local direct manifest
  declarations against a complete local inventory. Require corroboration
  from graph and source including tests. Veto uncertain namespaces, aliases,
  external or transitive packages and implicit use. Report only no observed
  use, never instructions to edit a manifest. Exercise linked, test-used,
  unreferenced and ambiguous dependencies in real packages.

## Source and design

* **R003, short identical implementations.** Index nontrivial whole bodies
  from 15 tokens through the lesser of 49 and the R001 limit. Raising
  R001 must not restore intentionally excluded bodies. Exact length-prefixed
  keys preserve literals. Do not duplicate a longer or normalized match.
  Test 14/15/49/50, custom thresholds, stubs and renamed identifiers.
* **M005, single-use abstraction.** Combine explicit private visibility,
  one caller, zero callees, straight-line compiler metrics (verify a real
  non-wrapper fixture above the compiler's six-expression cutoff) and a small
  single expression. Reject wrappers, dead or test-only code, generics,
  effect and contract boundaries and mutation. Test zero/one/two callers,
  semantic boundaries and nontrivial helpers.
* **M009, collapsible conditions.** Identify a direct nested if that is the
  only statement of an outer if. Require no else, pattern binding or sibling
  statements. Report the inner line, not a second depth metric. Test positive
  cases, else chains, bindings, comments, loops and adjacent statements.

## Historical comparison

Require explicit selection of H001, H002, H003 or H008 and a revision for full
comparison. Preserve ordinary diff and H006/H007 without a historical build.
Resolve one immutable Git tree for diff. Read regular source, manifests and
required lock data from Git objects into an exclusively created temporary
directory. Never check out files into the worktree, run project scripts,
follow symlinks or fetch dependencies. Validate names, scope, object types,
limits and manifest dependencies. Use frozen compiler queries and a separate
store. Clean up on success and failure. Skip expensive queries when the
selection does not require them; fail explicitly when requested evidence
is unavailable. Do not present a changed file as a regression by itself.

* **H001, complexity regression.** Compare unique matched C001 measurements
  by relative path and qualified name, mapping Git renames. Report increases
  over three points with old and new values. Test equality and threshold,
  added functions, missing evidence, line moves and pure renames.
* **H002, duplicate growth.** Compare whole-project exact body groups at
  the same token threshold. Count redundant copies as max(size minus one, 0).
  Report growth once per group, anchored to an added occurrence even if
  it sorts first. Test new, moved, unchanged and shrinking groups.
* **H003, newly unreachable code.** Compare compiler-backed D001 sets and
  definition inventories, distinguishing new definitions from lost callers.
  Retain newly dead definitions in unchanged files. Test caller removal,
  added dead code, pre-existing debt and library exclusions.
* **H008, production reachability lost to tests.** Compare both complete
  compiler reachability inventories for an explicit executable. Require the
  definition in the prior outline and absent from both prior dead and
  test-only sets, then present only in current test-only evidence. Omit
  added, ambiguous and library definitions. Retain transitions in unchanged
  files when the last production caller is removed elsewhere.

## Review gates

Test each independent slice before commit. Include disposable Git histories,
untrusted or incomplete historical data, paths with spaces, invalid revision,
cleanup, machine output, gate and baseline behavior. The adversarial reviewer
must challenge false positives and false clean runs. The coordinator reviews
each diff, runs native checks and integration tests, then commits locally.
