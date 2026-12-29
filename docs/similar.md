# `urubu similar`

`urubu similar` answers a narrower question than `urubu duplicates`: given one
function, or the functions in files changed since a Git revision, where is a
copy? It uses the same Blood lexer and clone indexes as the ordinary R001–R004
checks. It never runs the target application or its tests.

## Usage

```sh
urubu similar SYMBOL [PATH] [--format json] [--limit N]
urubu similar --changed-since REV [PATH] [--format json] [--limit N]
```

`PATH` defaults to `.` and must be a package or workspace root. `SYMBOL` can be
a source name such as `alpha` or `Box.run`, or a compiler-qualified name such
as `app.alpha` / `app.Box.run`. A short name that matches more than one
function is an error; use the qualified name. Source namespaces are combined
with function and method names when matching compiler definitions, so methods
with the same short name on different types remain distinct. The two modes are
alternatives: a second operand in change mode is a path, not a symbol.

Symbol mode compares that function with every other function in the scan.
Change mode treats every function in a tracked file changed since `REV`, plus
every function in an untracked nonignored file, as a target. It includes staged,
unstaged and untracked files. Gitignored files are not change targets, though
they remain in the scanned corpus unless excluded by `urubu.json`; an ignored
file can therefore appear as the other side of a match.

Examples:

```sh
urubu similar parse_header .
urubu similar app.parse_header ../project --format json
urubu similar --changed-since HEAD . --format json
urubu similar --changed-since main . --limit 25
```

## Match kinds

Matches are token based. Whitespace and comments do not affect them.

| Kind | Evidence |
| --- | --- |
| `exact` | Identical whole-body token sequence. Eligibility follows the configured R001/R003 ranges. |
| `renamed` | Whole-body match after numbering identifiers by first occurrence, as in R002. Literals, keywords and token order are preserved. |
| `near` | At least 90% Dice similarity over multisets of five-token sequences, using the R004 index. Bodies must contain 80 to 16,384 tokens. |
| `partial` | A substantial contiguous region of at least 40 identical tokens, even when the complete bodies differ. Bodies over 16,384 tokens are skipped. |

A pair is reported once, using the strongest available kind: exact, then
renamed, then near, then partial. Exact and renamed matching use the configured
`R001` and `R002` maxima; short exact matches also require the nontrivial-body
check used by R003. Near matching uses the existing two-page bounded index,
which retains at most four anchors per body and can miss distant or edited
clones.

Partial matching indexes 16-token anchors selected from 24-anchor windows.
It keeps at most 1,024 anchors per body, the first 64 occurrences of an anchor,
and 32 candidate anchor pairs per target, and reports one region per function
pair. Highly repeated boilerplate and some regions beyond those caps can be
missed. These bounds keep the command from comparing every function pair.

## Output

Human output prints one line per match followed by its evidence. JSON uses a
v1 envelope:

```json
{
  "schema_version": 1,
  "count": 1,
  "matches": [
    {
      "kind": "exact",
      "score": 100,
      "matched_tokens": 73,
      "left": { "path": "a.blood", "line": 10, "column": 5, "symbol": "alpha", "tokens": 73, "function_line": 10, "function_column": 5 },
      "right": { "path": "b.blood", "line": 20, "column": 5, "symbol": "beta", "tokens": 73, "function_line": 20, "function_column": 5 },
      "evidence": "identical body token sequence (73 tokens)",
      "differences": [],
      "limitations": []
    }
  ],
  "truncated": false,
  "limit": 100,
  "limitations": [ "..." ]
}
```

`matches` is the only match array; there is no duplicate `findings` array and
no repeated flat location fields. These are not policy findings and do not
enter baselines or gates. `left` and `right` carry both complete locations.
For `partial`, their line and column point at the matching region; for the
other kinds they point at the function. `function_line` and `function_column`
always point at the function. `count` is the number of returned matches.

`--limit N` caps the number of matches across all kinds. The default is 100,
the maximum is 1000, and `0` (or omitting the option) selects the default.
When another distinct match exists beyond the cap, `truncated` is true. A
truncated run does not claim to have found every clone.

## Failures and limits

- Exit **0** means the analysis completed, whether or not it found matches.
  Exit **2** means bad usage, bad Git input, failed compiler evidence or an
  unreadable source. Diagnostics go to stderr and stdout stays empty.
- Compiler `map --outline --deps` and `lint --dead` output must validate exactly
  as they do for ordinary scans. A failed or partial compiler report is not a
  clean result. Pass `--read-only-store` to forward Blood's flag and fail
  closed with exit 2 if the store is missing or stale.
- A targeted production function must have exactly one compiler definition.
  Functions in test files (`tests/` directories, `*_tests.blood`,
  `*_test.blood`, `*_spec.blood`, or `tests.blood`) are matched lexically
  because Blood's production outline omits test files. If a non-test function
  has no compiler evidence, or has ambiguous compiler evidence, the command
  fails closed.
- Change mode resolves `REV` to one immutable tree with safe Git arguments.
  Untracked nonignored files are added with `git ls-files --others
  --exclude-standard`. A new file must still be compiler-visible unless it is a
  test file.
- Matches are not proof of semantic equivalence, and a partial match says
  nothing about the surrounding code. Review behavior before merging or
  deleting code.
- `--format human` (the default) and `--format json` are supported. Other
  report formats and rule selection are rejected for this command.
