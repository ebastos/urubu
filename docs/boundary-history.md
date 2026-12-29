# Boundary history (H011)

H011 is a historical regression rule for architecture boundaries. It compares
the validated compiler module graph of the current tree with the graph from a
resolved base revision. It never reads terminal compiler output and never runs
the target application.

## What is reported

- A dependency edge that is forbidden by the current `architecture.boundaries`
  policy and was not present in the base graph. The finding uses the origin
  module as `path`, `origin -> target` as `symbol`, and the reference count as
  `actual`.
- A dependency cycle whose canonical member set was not present in the base
  graph. Members are deduplicated and sorted so compiler ordering cannot
  create a false regression. Single-module cycles are left to ordinary
  compiler/analysis behavior.
- A forbidden `needs` or `fails` requirement matching the current
  `architecture.effect_boundaries` policy (including `std.sys.Host`
  subsumption for `forbid_needs`) that was not present on the same
  `(module, name, kind, entry)` in the base revision's validated outline
  definitions. See [effect boundaries](effects.md).

An existing forbidden edge is not reported again when only its reference
count changes. A cycle with the same members in a different order is also not
new. An existing forbidden effect or failure on the same function is also not
new. New findings are project-relative: absolute paths, drive-prefixed paths,
parent traversal, empty names, zero-count edges and self edges are ignored.
`project.exclude` is applied to both dependency endpoints, every cycle
member, and both the module and file of effect-boundary definitions.
Single-module packages with empty `deps` and `cycles` still run effect
boundary comparison when compiler definitions are present.

## Evidence and limitations

Graph evidence comes from the same `blood map --outline --deps` report used by
ordinary module analysis, decoded as compiler JSON. Reports with skipped
definitions, malformed JSON, a missing required field, or a reached dependency
limit are rejected. H011 requires a revision, as do the other historical
compiler rules. Missing or refused historical evidence exits 2 rather than
producing a clean result.

Module names are the compiler's project-relative names. H011 does not infer
renames or semantic module equivalence; it compares the names the compiler
reported for the two trees. Effect-boundary identity is `(module, qualified name,
kind, effect)`, so moving a function to another file in the same module stays
silent while renaming it or moving it to another module looks new. Narrowing
`std.sys.Host` to a subsumed service is not reported because base
`std.sys.Host` already covers its 13 services. It compares whole graphs, not diff hunks, so a
new edge can be reported even when the origin file itself did not change.
The current tree must be a valid Blood project and is scanned read-only;
Blood may update its compiler store.

## Usage

```sh
urubu diff HEAD --select H011
urubu diff HEAD --compare          # includes H011 when enabled
urubu review --base HEAD --select H011
```

H011 has no independent threshold. Its severity can be configured through
the ordinary rule policy.
