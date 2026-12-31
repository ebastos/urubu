# Effect boundaries (A008), provider boundaries (A009) and surface (C008)

Urubu reads `needs` and `fails` sets directly from Blood's compiler-validated
function signatures in `blood map --outline`. No source regex or terminal text
is parsed.

## Rules

| Rule | Default | Threshold | Meaning |
| --- | --- | --- | --- |
| `A008` | `error` | None | Function `needs` or `fails` entry matching `architecture.effect_boundaries`. Silent without a matching boundary. |
| `A009` | `warning` | None | Explicit provider matching `architecture.provider_boundaries`. Silent without a matching boundary. |
| `C008` | `off` (opt-in) | `> 5` | Combined count of `needs` and `fails` entries on a function signature. Measurement is retained in `stats`. |

`A008` has provenance `compiler` and `config`; setting `rules.A008.max` is
rejected. `C008` has provenance `compiler`; enable it via `--select C008`,
`--select C`, `urubu complexity`, or a non-`off` `rules.C008` entry, and
override its limit with `rules.C008.max`.

## Local wiring

A function can establish a provider without adding it to its signature.
Use A009 to keep that wiring out of a directory:

```json
{"architecture":{"provider_boundaries":[
  {"from":"domain/**","forbid_provide":["std.Unsafe","std.sys.Host"]}
]}}
```

The source directory is relative to the scan root (`.` at the root).
A009 matches dotted names in explicit provider lists, including sibling
providers. It does not resolve aliases or expand bundles. Unlike A008,
it does not expand Host into individual services. H011 reports newly
forbidden wiring, H015 reports removed restrictions, and H020 reports new
explicit `std.Unsafe` sites not already reported by H011.

Empty or malformed `fn` signatures fail analysis closed (exit 2) rather than
producing a clean result.

## Configuration schema

Configure effect boundaries under `architecture.effect_boundaries` in
`urubu.json`:

```json
{
  "architecture": {
    "effect_boundaries": [
      {
        "in": "domain/**",
        "forbid_needs": ["std.sys.Fs", "std.sys.Net"],
        "forbid_fails": ["std.sys.IoError"]
      }
    ]
  }
}
```

Validation rules enforced by the policy parser:

- `architecture` must be a non-empty object containing only `boundaries` and/or
  `effect_boundaries`, with no duplicate keys.
- `architecture.effect_boundaries` must be an array of objects.
- Each entry object accepts only `in`, `forbid_needs`, and `forbid_fails`, with
  no duplicate keys.
- `in` is required and must be a non-empty string after trimming whitespace.
- At least one of `forbid_needs` or `forbid_fails` is required.
- When present, `forbid_needs` and `forbid_fails` must be non-empty arrays of
  non-empty strings after trimming whitespace.

`A008` skips functions whose file or compiler module matches `project.exclude`. Each
emitted finding uses `symbol: "<fn> <kind> <effect>"` (where `<kind>` is
`needs` or `fails`), keeping baseline identities distinct per function, kind,
and effect.

## Matching semantics

### Module glob (`in`)

`in` matches compiler module paths separated by `/`:

- A pattern without `/` matches any single segment of the module path.
- A pattern containing `/` matches path segments as a prefix.
- `*` matches within one segment, `**` matches zero or more segments, and `?`
  matches one byte.

### Effect and failure patterns

`forbid_needs` and `forbid_fails` perform full matches against dot-separated
segments (`.`):

- `*` matches characters within a single dot segment.
- `**` matches zero or more dot segments.
- `?` matches one byte within a dot segment.

### `std.sys.Host` subsumption

For `forbid_needs` only, a function requiring `std.sys.Host` also violates a
pattern matching any of the 13 services subsumed by `std.sys.Host`:

- `std.sys.Fs`
- `std.sys.Clock`
- `std.sys.Process`
- `std.sys.Net`
- `std.sys.Unix`
- `std.sys.Dns`
- `std.sys.Poll`
- `std.sys.Signals`
- `std.sys.Env`
- `std.sys.Stdio`
- `std.sys.Tty`
- `std.sys.Random`
- `std.sys.TlsRoots`

Subsumed findings report `std.sys.Host` in `symbol` and name the matched
service in `message`. `forbid_fails` does not apply `std.sys.Host`
subsumption.

## Historical checks

### Boundary history (`H011`)

In addition to forbidden module edges and new cycles, `H011` compares
`previous.definitions` and `current.definitions` under the current
`architecture.effect_boundaries` policy. See
[boundary history](boundary-history.md).

- A forbidden `needs` or `fails` entry on a `fn` definition whose
  `(module, name, kind, entry)` tuple was absent from the base revision is
  reported as an `H011` error (`actual: 1`, `limit: 0`,
  `symbol: "<name> <kind> <entry>"`, `path: <file>`, `line: 0`, `column: 0`).
- Pre-existing forbidden requirements are not reported again. Narrowing a
  function from `std.sys.Host` to one of its 13 subsumed services (e.g.
  `std.sys.Fs`) is not reported as a new regression because `std.sys.Host` in
  the base revision already covered those services. Widening from a specific
  service to `std.sys.Host` is a new requirement and is reported.
- `project.exclude` is checked against both the function's module and file.
- Single-module packages with empty `deps` and `cycles` still run `H011`
  effect-boundary checks when definitions are present.
- Empty or malformed `fn` signatures fail the comparison closed (exit 2).

### Policy history (`H015`)

`H015` audits removed `architecture.effect_boundaries` entries between the
historical `urubu.json` and the current configuration. See
[policy history](policy-history.md).

- Each trimmed `(in, kind, pattern)` entry is compared with unambiguous
  length-prefixed keys and deduplicated.
- Removing an entire boundary object or removing any single pattern from
  `forbid_needs` or `forbid_fails` emits one `H015` warning at the
  configuration path with `symbol: "<in> <kind> <pattern>"`,
  `message: "Policy relaxed: removed effect boundary <in> forbid_<kind> <pattern>."`,
  and `actual: 1`.
- Adding a new `effect_boundaries` entry or pattern tightens policy and emits
  no `H015` finding.
