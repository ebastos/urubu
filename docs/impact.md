# Impact query

`urubu impact SYMBOL [PATH] [--kind calls|types|traits|impls|all] [--format human|json] [--limit N]`
and `urubu impact --changed-since REV [PATH] [--kind calls|types|traits|impls|all] [--format human|json] [--limit N]`
answer "what calls or references this symbol (or changed definitions)?" from
compiler evidence. It is a bounded graph query, not a findings scan and not a
refactoring recommendation. It never runs the target application or its tests.

## Scope and traversal

* `PATH` defaults to `.` and must be a package or workspace root. The symbol
  may be qualified (`app.helper`) or an unambiguous short name (`helper`).
  Missing and ambiguous symbols exit 2 with a diagnostic on stderr.
* The target signature, file, module and kind come from
  `blood --json map --outline`. Signatures are the compiler's outline text,
  so they retain `needs`, `fails`, `ensures`, `requires`, `mut` and `move`
  when present. Empty fields mean unknown; in particular, a test block used
  as the target has no outline signature.
* Direct callers come from `blood --json show --callers --kind KIND`, in
  batches of up to 64 symbols. When `--kind` is omitted, function and test
  targets default to `calls`, while non-function definitions (`struct`, `enum`,
  `type`, `refined`, `trait`, `effect`, `const`) default to `all`. An explicit
  `--kind calls|types|traits|impls|all` overrides the first-hop edge kind.
  Deeper hops (`depth > 1`) expand referencing functions with `calls` edges
  and, when the target query uses a non-`calls` edge kind, expand non-test
  non-function referencers (such as `struct`, `enum`, `trait` or `impl`) with
  that same edge kind so nested type/trait/effect chains trace all the way to
  functions, entry points and test blocks. Traversal is breadth-first and
  deterministic: each frontier is sorted by edge kind and operand, batched in
  homogeneous slices of up to 64 symbols, and every caller list is sorted by
  name, file, kind and line before admission. Every caller record is validated
  (`target`, `mode=direct`, `edges` matching the queried kind, `count`, depth 1,
  nonempty identity). A malformed, partial or inconsistent batch fails the query
  instead of producing a partial report.
* Non-test referencers are expanded: function callers use `calls`, and when the
  query starts with a non-`calls` edge kind, non-function referencers use that
  same edge kind. Test blocks (`kind=test`) are roots and are reported but not
  expanded. Already visited definitions (including recursion and mutually
  recursive types) do not create duplicates or loops. Non-function referencers
  are not expanded when the query uses `--kind calls`.
* Private definitions are expanded with the compiler's `<file>:<qualified-name>`
  operand form. This keeps file identity when workspace packages declare the
  same qualified private name, including private functions and non-function
  definitions in test files. Such same-name callers remain separate records; a
  plain private name would be ambiguous to the compiler.
* Test-file definitions are discovered from compiler JSON. Test blocks enumerate
  their files, then `map --outline --all --file ...` supplies all definitions
  in those files (functions, structs, enums, traits, effects, constants, etc.),
  filtering out `kind=test` blocks to avoid colliding with helper definitions.
  Matched test-file definitions retain their `file`, `kind`, `module` and `sig`
  so test-only non-functions also default to `--kind all` and use file-qualified
  operands when private. Both compiler probes pass `--all`; without it Blood
  0.0.26 may return a truncated grouped index instead of an array for a large
  result. A grouped or otherwise malformed inventory is an error, not an empty
  set. Files that contain no test blocks are not in this inventory, so private
  helpers in those files are not specially indexed.
* Callers are classified as `test_only` when the compiler reports a test
  block or the file is a test file (`tests/`, `_tests.blood`, `_test.blood`,
  `_spec.blood`, `tests.blood`). Other callers are production callers. This
  is a caller-location classification, not a reachability proof: a production
  function used only by tests is still a production caller of the target.
* `modules` lists the modules of the target and included callers. Compiler
  outline modules are preferred; test-only files use their directory. The
  root module is `.`.
* `entry_points` lists the target and included callers whose names match an
  `entry` field. Entries are read from the root `package.blood`, or from
  explicit/expanded workspace members in `workspace.blood`. Workspaces with
  unsupported member declarations or manifests may have an incomplete entry
  list. Entry names are not inferred from a `.main` suffix.

## Limits and honesty fields

`--limit N` is the maximum number of unique caller records, excluding the
target. `0` or an omitted option uses the default of 200; the maximum is
1000. A larger value is a usage error. Reaching the limit does not hide the
fact: the report has `scope.truncated=true` and `scope.complete=false`, and
human output says that additional unique callers were omitted. If the limit
is reached exactly and every remaining caller is already represented, the
report is complete.

When traversal stops early, `scope.callers`, `production_callers`,
`test_callers`, `modules` and `entry_points` describe only included records,
not the whole project. `tests_executed` is always false. `scope.read_only_store` is true when
`--read-only-store` is passed. In read-only-store mode, `impact` forwards
`--read-only-store` to Blood and checks store freshness with `blood lint
--dead` before querying `map`/`show`, so both missing and dirty/stale stores
fail closed with exit 2. `scope.root` is the path argument as supplied.
Compiler store updates follow the same rules as other Urubu scans; the source
tree is not modified.

The query is structural. It does not run `blood lint --dead` or typecheck the
project, and it does not run tests. A package with semantic errors can still
produce a structural caller report; run `urubu check` for compiler-backed
validity and reachability findings. A syntax/load failure, skipped outline,
saturated outline, missing symbol, or malformed compiler JSON exits 2.

## JSON v1 query document

`--format json` writes one object. `schema_version` is 1, `count` is the
length of `callers`, and the object has no `findings` array because this is
not a scan. Example:

```json
{
  "schema_version": 1,
  "command": "impact",
  "target": {
    "name": "demo.helper",
    "file": "main.blood",
    "module": ".",
    "kind": "fn",
    "signature": "fn helper(x: i64) -> i64",
    "entry_point": false
  },
  "count": 1,
  "callers": [
    {
      "name": "demo.main",
      "file": "main.blood",
      "line": 3,
      "module": ".",
      "kind": "fn",
      "depth": 1,
      "test_only": false,
      "entry_point": true,
      "signature": "pub fn main() -> i64 needs { std.sys.Stdio }"
    }
  ],
  "scope": {
    "root": ".",
    "limit": 200,
    "callers": 1,
    "production_callers": 1,
    "test_callers": 0,
    "modules": ["."],
    "entry_points": ["demo.main"],
    "max_depth": 1,
    "truncated": false,
    "complete": true,
    "tests_executed": false,
    "edges": "calls"
  }
}
```

A zero line means unknown. `depth` starts at 1 for direct callers and
increases by one for each expanded caller level. `scope.edges` records the
first-hop edge kind used for the target (`calls`, `types`, `traits`, `impls`
or `all`). `complete` is the negation of `truncated` for the requested caller
limit (and in `--changed-since` mode is also `false` when `removed` is
nonempty); it does not claim that every workspace manifest or external consumer
is known. Impact exits 0 for a completed query and 2 for usage, compiler or
validation failures. It has no findings gate, so `--fail-on` does not change
a successful query's status.

Human output is the default. `--kind` applies only to `impact`. `--output FILE`
uses the same exclusive-create rule as other reports, and `--quiet` suppresses
stdout. `--changed-since REV` is mutually exclusive with `SYMBOL`. Other
formats, `--select`, `--ignore`, `--severity`, `--baseline` and `--compare`
are not impact options; scans remain the way to use them.

## Change-scoped mode (`--changed-since REV`)

`urubu impact --changed-since REV [PATH]` scopes the blast radius to definitions
that actually changed relative to Git revision `REV`, plus all definitions in
newly added or untracked nonignored `.blood` files. Like `similar
--changed-since`, `PATH` accepts bare relative directories (for example
`sub`) as well as `./sub` or absolute paths:

* `REV` is resolved once to an immutable Git tree OID. Tracked changed paths
  (working-tree and staged differences from `REV`) come from
  `git diff --no-ext-diff --no-textconv --no-renames --relative --name-only -z`,
  and untracked nonignored paths come from
  `git ls-files --others --exclude-standard -z`. Manifests (`package.blood`,
  `workspace.blood`) and non-source files are skipped.
* Working-tree entries are inspected via parent directory listings for every
  ancestor component inside `PATH` (not just leaf existence checks). Symlinks,
  directories and other nonregular files at changed `.blood` paths or their
  ancestor directories fail closed with exit 2. Current source files and prior
  blobs are both bounded to 4 MiB and checked against NUL bytes and invalid
  UTF-8.
* Prior blobs for modified `.blood` files are read via `git ls-tree` and
  `git cat-file blob` (bounded to 4 MiB per blob; missing, oversized, nonregular
  or non-UTF-8 blobs fail closed with exit 2).
* Modified files are lexed before and after with `source_scan`. Each top-level
  declaration (`fn` including companion methods `Type.method`, `struct`,
  `enum`, `trait`, `effect`, `service`, `layer`, `bundle`, `const`, `type`,
  `refined`, `impl` — including dotted names such as `layer Greet.Plain`) is
  mapped to an ordered list of length-prefixed canonical token fingerprints
  prefixed with the active `namespace` (including modifiers and attributes,
  ignoring comments and whitespace). Changing a file's `namespace` marks its
  declarations changed. Definition matching strips the longest matching
  active `namespace` prefix and compares exact declaration names (no
  container-prefix fallback, so editing `struct Bot` does not select untouched
  `Bot.bump` methods). Untouched sibling declarations keep identical
  fingerprints and are excluded from `targets`. Comment-only or whitespace-only
  edits select no targets.
* Newly added and untracked `.blood` files select all outline and non-test
  test-file definitions in those files. If a modified or new file has changed
  or added non-test declarations but zero matching compiler outline definitions,
  the query fails closed with exit 2 instead of silently skipping the file.
* Deleted tracked `.blood` files (for example `deleted.blood`) and removed or
  renamed-away declarations (for example `helpers.blood:old_fn`) are recorded in
  `removed` (omitted from JSON when empty). Whenever `removed` is nonempty,
  `scope.complete` is `false` and human output prints an `Omitted removals` line
  pointing to `urubu review` for H003/H014.
* Selected definitions are sorted deterministically by `(name, file, kind)`,
  seeded into `visited` and `caller_keys` (so targets are never re-expanded or
  duplicated inside `callers`), and walked with the same bounded deterministic
  BFS as single-symbol mode.
* When `--kind` is omitted, each target uses its own default edge kind (`calls`
  for `fn`/`test`, `all` for non-functions). Each BFS batch expands using its
  own edge kind. `scope.edges` is the requested `--kind`, `"calls"` when no
  targets changed, the shared edge kind when all targets match, or `"mixed"`
  when both function and non-function targets changed.

### Change-mode JSON v1 document

```json
{
  "schema_version": 1,
  "command": "impact",
  "revision": "HEAD",
  "target_count": 2,
  "targets": [
    {
      "name": "demo.Config",
      "file": "helpers.blood",
      "module": ".",
      "kind": "struct",
      "signature": "pub struct demo.Config",
      "entry_point": false
    },
    {
      "name": "demo.used_a",
      "file": "helpers.blood",
      "module": ".",
      "kind": "fn",
      "signature": "pub fn used_a(x: i64) -> i64",
      "entry_point": false
    }
  ],
  "count": 1,
  "callers": [
    {
      "name": "demo.main",
      "file": "main.blood",
      "line": 3,
      "module": ".",
      "kind": "fn",
      "depth": 1,
      "test_only": false,
      "entry_point": true,
      "signature": "pub fn main() -> i64"
    }
  ],
  "scope": {
    "root": ".",
    "limit": 200,
    "callers": 1,
    "production_callers": 1,
    "test_callers": 0,
    "modules": ["."],
    "entry_points": ["demo.main"],
    "max_depth": 1,
    "truncated": false,
    "complete": true,
    "tests_executed": false,
    "edges": "mixed"
  }
}
```

When deletions occur, `removed` is included (e.g. `"removed": ["helpers.blood:old_fn"]`)
and `scope.complete` is `false`. Passing more than one positional argument with
`--changed-since` (such as a symbol and a path), passing both a symbol and
`--changed-since`, or supplying an invalid revision exits 2 with empty stdout.
