# Historical contract checks

H012-H014 and H017-H025 compare the current tree with one Git revision.
They are historical checks: request them with `diff REV --compare`,
`--changed-since REV --compare`, or an explicit `--select` containing one of
these IDs. Selecting the `H` family alone does not build a historical tree.

## Public shapes, wiring and metadata

H019 and H023 match unique, explicitly public compiler names of the same
kind across revisions, including file moves. The map header alone does not
include members. Urubu compares source tokens, ignoring whitespace and
comments. Struct members are matched by name, ignoring private fields.
Changes only to defaults or additions with defaults are informational.
Other changes, including enum order or payload changes, warn. H023 compares
trait and service operations including effects and ownership, skipping
default implementation bodies. A change is not proof of a broken consumer.
For a disappeared declaration see H014; to find callers use `impact`.

H020 compares counts by source path (following Git renames), enclosing name
and explicit provider. Changing nested lists to sibling lists alone is
silent. H011 takes precedence for a provider forbidden under current policy.
These are lexical checks: no expansion of aliases, bundles or generated
code, and no claim about the extent of an unsafe block.

H021 compares `allow` and `affine` as sets and reports disabling `lexicon`,
`cache_keys` or `blood_repo`. Removing a file restores defaults. H022
compares each top-level `Ffi` field, including symbols, archives and native
link settings, without disclosing literal values. Reordering entries inside
a list can count as a change. This is not a full manifest type checker.
H024 reports new conflicting manifest and root `.blood-version` pin pairs
at info when selected. It does not inspect external CI configuration.

Select only H017, H018, H021, H022, H024 and/or H025 to read bounded metadata
snapshots without running Blood. H025-selected reviews materialize tracked direct-child
`.github/workflows/*.yml` and `*.yaml` files into snapshots. Normal
compiler-backed comparisons retain their restrictions on historical native
settings, remote sources and toolchain pins. The metadata path does not relax
those restrictions.

## Evidence and safety

For H012-H014, both inventories come from `blood --json map --outline --deps
--limit` and `blood --json lint --dead`, validated with the same rules as
H001/H003: nonzero compiler failures, skipped definitions, truncated
dependency graphs, missing fields and inconsistent dead counts fail the
comparison. These are the same reports captured once for the current scan and
once for the historical tree, shared with the other compiler-backed checks;
they are not collected again for contract rules. H017 and H018 need no
compiler report. A failed contract comparison is exit 2, never a clean result.

Historical source comes from the same private Git snapshot and isolated
compiler store as the other comparison checks. Urubu does not check out the
revision, run the target, or trust compiler terminal text. H017 reads tracked
`package.blood` files and H018 reads tracked `package.blood` and
`workspace.blood` files from both snapshots without requiring a historical
compiler. Manifest syntax is checked by a top-level field parser, and by the
compiler when a compiler report is collected for another rule. H017
interprets only top-level `caps`/`test_caps`; H018 interprets nested
`Dep`/`Grant` authority.

The v1 Finding shape is unchanged. `actual` is the number of reported
signature changes, added set entries, added capability groups or grant
reroutes (a reroute counts as one fact), and `limit` is zero (there is no
threshold). Severity is configurable; there is no `max`.

## Identity, moves and ambiguity

Explicit public visibility comes from the compiler signature prefix `pub `.
A qualified name that occurs more than once in either inventory is ambiguous
and is skipped. Formatting is ignored by comparing length-prefixed token
sequences, not raw source text.

* H012 matches public functions by qualified name across the project, so a
  function that moves to another file is still the same API. It compares
  parameter names, types and `mut`/`move` ownership, result type, generics,
  and `requires`/`ensures` contract clauses. `needs`/`fails` belong to H013.
* H013 matches functions by tracked path and qualified name, mapping detected
  Git renames. A move without a detected rename is not guessed to be the same
  function. Public and private functions are covered.
* H014 matches public declarations by qualified name and kind. Moving a
  declaration, including a Git rename, is not a removal. A public declaration
  that becomes private is reported.
* H017 compares the same manifest path in both revisions. Workspace members
  are discovered from the tracked index, not from a glob guess.
* H018 matches dependency names within `deps`/`test_deps` and grant targets
  (the last `via` name) within each manifest path, mapping detected manifest
  renames. Moving a dependency between production and test lists is compared
  by effective production and test authority, not as a new dependency.

## Rules

| Rule | Reports | Deliberately not reported |
| --- | --- | --- |
| H012 | A changed explicitly public function signature, including `mut`/`move` ownership and `requires`/`ensures`. | Formatting-only edits, `needs`/`fails` edits (H013), added or removed functions (H014 covers removals), and ambiguous names. |
| H013 | A strict superset of a function's `needs` or `fails` set, for public or private functions. | Replacement or narrowing of a set, reordering, absent versus empty sets, and moved functions without a rename match. |
| H014 | Removal or demotion of an explicit public `fn`, `struct`, `enum`, `const`, `type`/`refined`, `trait`, or `effect` declaration. | Added API, public fields or enum variants (the outline has no separate rows for them), and ambiguous names. |
| H017 | Added effective package capabilities from `caps`/`test_caps`, including test-only additions. | `Dep.caps`, grants, `allow_ffi`, `ffi`, and dependency capability changes (H018). |
| H018 | Added dependency or grant authority (`Dep.caps`, `Dep.allow_ffi`, `Dep.allow_callbacks`, `Grant.caps`, `Grant.allow_ffi`, `Grant.allow_callbacks`, including test-only dependency additions) or a root Grant `via`-chain reroute, including reordering. | Removed or narrowed authority without a reroute; source-only changes without authority growth; reordering dependency caps; package `caps`/`test_caps` (H017); new dependencies with no authority; `Ffi` declarations. |

### Manifest capability semantics

`caps` omitted means unrestricted host access, so adding an explicit list can
only narrow authority and is not H017. An explicit `caps` list that gains an
entry is reported. Removing the `caps` restriction reports `all host
capabilities` because the compiler has no finite list for that transition.

`test_caps` omitted adds nothing. Test authority is the union of production
`caps` and `test_caps`. Moving a capability from `test_caps` to `caps` widens
production access and is reported; moving it the other way does not change
test authority and is not reported. Repeated entries are a set.

### Dependency and grant authority semantics

`Dep.caps` is a hard grant: omitting it or writing `[]` grants no host
capabilities (default-deny), unlike package `caps`. Adding a capability to a
dependency is therefore reported, while removing one is narrowing and is not.
Production authority comes from `deps`; test authority is the union of `deps`
and `test_deps`. Moving a capability from `test_deps` to `deps` widens
production access and is reported; moving it the other way is not. Repeated
entries are sets.

`allow_ffi` and `allow_callbacks` are tracked alongside caps. A new dependency
with no caps, FFI or callbacks has no authority delta and is not reported. A
new `Grant` or dependency with caps/FFI/callbacks is reported. Grants are
keyed by their target (last name in `via`); changing a root Grant's `via`
chain is a reroute finding (order matters), even without authority growth,
while changing `source` alone is not a finding. Malformed known fields, duplicate
dependency names, a dependency in both `deps` and `test_deps`, duplicate grant
targets, and invalid capability or string lists fail the comparison instead
of being ignored.

### Preconditions and postconditions

Blood 0.0.30 emits `requires` and `ensures` in compiler signatures, and H012
includes both in the canonical signature comparison. H012 reports a changed
postcondition but does not attempt to prove logical weakening or strengthening.

## Limits

These checks compare declarations, not semantic compatibility or downstream
call sites. H012 can report a parameter rename even though Blood calls are
positional; that is intentional signature visibility, not a claim that the
source is broken. H013 does not infer effects that the compiler omitted.
H014 cannot see public fields or variants separately, H017 does not
evaluate dependency or grant authority, and H018 does not resolve grant
chains or prove that declared authority is reachable. As with H001-H003,
ordinary (compiler-backed) comparison refuses unsupported historical
manifests, symlinks, remote dependency declarations and unsupported native
build instructions. Metadata-only selections (H017, H018, H021, H022, H024,
H025) read manifests without those refusals and never fetch anything; see
[comparison limits](rules.md#comparison-limits).
