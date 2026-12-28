# Historical contract checks

H012, H013, H014 and H017 compare the current tree with one Git revision.
They are historical checks: request them with `diff REV --compare`,
`--changed-since REV --compare`, or an explicit `--select` containing one of
these IDs. Selecting the `H` family alone does not build a historical tree.

## Evidence and safety

For H012-H014, both inventories come from `blood --json map --outline --deps
--limit` and `blood --json lint --dead`, validated with the same rules as
H001/H003: nonzero compiler failures, skipped definitions, truncated
dependency graphs, missing fields and inconsistent dead counts fail the
comparison. These are the same reports captured once for the current scan and
once for the historical tree, shared with the other compiler-backed checks;
they are not collected again for contract rules. H017 needs no compiler
report. A failed contract comparison is exit 2, never a clean result.

Historical source comes from the same private Git snapshot and isolated
compiler store as the other comparison checks. Urubu does not check out the
revision, run the target, or trust compiler terminal text. H017 reads tracked
`package.blood` files from both snapshots without requiring a historical
compiler. Manifest syntax is checked by a top-level field parser, and by the
compiler when a compiler report is collected for another rule; nested
`Dep.caps` and workspace grants are not interpreted.

The v1 Finding shape is unchanged. `actual` is the number of reported
signature changes, added set entries or added capability groups, and `limit`
is zero (there is no threshold). Severity is configurable; there is no `max`.

## Identity, moves and ambiguity

Explicit public visibility comes from the compiler signature prefix `pub `.
A qualified name that occurs more than once in either inventory is ambiguous
and is skipped. Formatting is ignored by comparing length-prefixed token
sequences, not raw source text.

* H012 matches public functions by qualified name across the project, so a
  function that moves to another file is still the same API. It compares
  parameter names, types and `mut`/`move` ownership, result type, generics,
  and `requires`/contract clauses. `needs`/`fails` belong to H013.
* H013 matches functions by tracked path and qualified name, mapping detected
  Git renames. A move without a detected rename is not guessed to be the same
  function. Public and private functions are covered.
* H014 matches public declarations by qualified name and kind. Moving a
  declaration, including a Git rename, is not a removal. A public declaration
  that becomes private is reported.
* H017 compares the same manifest path in both revisions. Workspace members
  are discovered from the tracked index, not from a glob guess.

## Rules

| Rule | Reports | Deliberately not reported |
| --- | --- | --- |
| H012 | A changed explicitly public function signature, including `mut`/`move` ownership and `requires`. | Formatting-only edits, `needs`/`fails` edits (H013), added or removed functions (H014 covers removals), and ambiguous names. |
| H013 | A strict superset of a function's `needs` or `fails` set, for public or private functions. | Replacement or narrowing of a set, reordering, absent versus empty sets, and moved functions without a rename match. |
| H014 | Removal or demotion of an explicit public `fn`, `struct`, `enum`, `const`, `type`/`refined`, `trait`, or `effect` declaration. | Added API, public fields or enum variants (the outline has no separate rows for them), and ambiguous names. |
| H017 | Added effective package capabilities from `caps`/`test_caps`, including test-only additions. | `Dep.caps`, workspace grants, `allow_ffi`, `ffi`, and dependency capability changes. |

### Manifest capability semantics

`caps` omitted means unrestricted host access, so adding an explicit list can
only narrow authority and is not H017. An explicit `caps` list that gains an
entry is reported. Removing the `caps` restriction reports `all host
capabilities` because the compiler has no finite list for that transition.

`test_caps` omitted adds nothing. Test authority is the union of production
`caps` and `test_caps`. Moving a capability from `test_caps` to `caps` widens
production access and is reported; moving it the other way does not change
test authority and is not reported. Repeated entries are a set.

### Preconditions and postconditions

Blood 0.0.25 emits `requires` in compiler signatures, and H012 includes it.
`ensures` is rejected as `not_built_yet` by this compiler, so there is no
reliable postcondition evidence to compare. If a future compiler emits
`ensures`, the same canonical signature comparison retains it; H012 does not
attempt to prove logical weakening or strengthening.

## Limits

These checks compare declarations, not semantic compatibility or downstream
call sites. H012 can report a parameter rename even though Blood calls are
positional; that is intentional signature visibility, not a claim that the
source is broken. H013 does not infer effects that the compiler omitted.
H014 cannot see public fields or variants separately, and H017 does not
evaluate dependency grant chains. As with H001-H003, a comparison refuses
unsupported historical manifests, symlinks, remote dependencies and
toolchain overrides; see [comparison limits](rules.md#comparison-limits).