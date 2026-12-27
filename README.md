# Urubu

Urubu is a local code health checker for Blood. It combines compiler
reachability and dependency data with token-based source checks and optional
Git analysis. It never runs the target application or its tests. The Blood
toolchain can update its own project store during a scan.

## Build and run

Use Blood **0.0.25** on PATH. Git is needed for history and diff commands.
There are no other runtime dependencies. From this repository:

```sh
blood check
blood test
blood lint
blood build -o urubu
./urubu doctor
./urubu check .
./urubu complexity . --select C001
./urubu rules
./urubu explain D001
```

Use a package or workspace root, not an individual source file. To analyze
another project, pass its directory after the command. For example:

```sh
./urubu check ../blood-procnet --select D,C001
```

An example finding:

```text
procnet.blood:107: warning [C001] procnet.format_ipv6: Cyclomatic complexity (actual 21, limit 10)
```

This compares the measured complexity of 21 against the default limit of 10.
It does not mean the implementation is wrong. Inspect the decisions and
their test coverage before splitting a function.

## Commands

| Invocation | Result |
| --- | --- |
| `check [PATH]` | All ordinary checks. Running without arguments checks the current directory. |
| `dead`, `complexity`, `duplicates`, `architecture`, `smells` | Focus on one rule family. |
| `stats` | Show collected threshold metrics, including nonviolations. Not a quality gate or a complete symbol inventory. |
| `hotspots` | Churn and churn weighted by complexity for tracked files. |
| `diff REV [PATH]` | Findings in tracked files changed since REV, plus growth metrics. Equivalent to `check --changed-since REV`. |
| `baseline create [PATH]` | Record current findings, normally in PATH/urubu-baseline.json. |
| `report [PATH]` | Run a scan with the same gates and format options as check. |
| `init [PATH]` | Create a minimal urubu.json without replacing an existing file. |
| `rules`, `explain ID`, `doctor` | List rules, explain one rule or print local tool versions. |

Run `./urubu --help` for options. Use `--select C,D001` for a family and a
single ID, `--ignore C003` to subtract a rule, and `--severity warning` to
hide info. An explicit selection can re-enable a disabled rule; ignore wins.
The command family still limits the results. Scans require valid compiler
data even for a source-only selection. The lexical scan includes test files
but skips hidden paths, symlinks, build, target, vendor and manifests.

## Configuration

The default is `urubu.json` at the analyzed root. Use `--config FILE` to
replace it. An example:

```json
{
  "project": { "exclude": ["generated/**", "**/*.gen.blood"] },
  "rules": {
    "C001": { "max": 12, "severity": "error" },
    "D002": "off",
    "R001": { "max": 59 },
    "M008": "info"
  },
  "architecture": {
    "boundaries": [
      { "from": "domain", "forbid": ["http", "database"] }
    ]
  }
}
```

Use positive integer maxima. A metric equal to its limit passes, so a clone
limit of 59 reports bodies of 60 tokens or more. Non-threshold rules take
severity only: info, warning, error or off. Patterns match path segments;
`*` stays within a segment, `**` crosses directories and `?` matches one
byte. Compiler module names are directory paths. Exclusions filter findings
and source indexing, not the project's compiler dependency graph.

For a specific exception, place a comment on the target line or immediately
before the next line of code. Give exact rule IDs and a nonempty reason:

```blood
// urubu:ignore C001,C007 - Keep protocol transitions together for review.
```

## CI and regression checks

```sh
./urubu baseline create .
./urubu check . --baseline urubu-baseline.json --fail-on warning
./urubu diff HEAD~1 . --format json
./urubu report . --format sarif -o findings.sarif --fail-on never
```

Exit **0** means below the gate, **1** means findings at or above the gate,
and **2** means invalid usage, invalid data or failed analysis. The default
gate is error. `--fail-on never` disables only the findings gate. Baseline
creation records findings without applying a gate. Report and baseline paths
must be new files. To refresh a baseline, write to a different path, review
the changes and replace the old file yourself.

Baselines match rule, path, symbol or context, and occurrence within that
identity. They ignore line movement and let new or worse findings through.
Use comparable selections and thresholds. A changed file is not necessarily
a regression: diff compares tracked paths to a single Git tree, not two
compiler runs. Stage new files to include them. Use a baseline to distinguish
existing problems from new ones. Churn uses available history, so shallow
clones can undercount it.

Formats: human, JSON, SARIF 2.1.0, Markdown and standalone HTML. For automation
use `--format json`: the v1 object has schema_version, count and findings.
Each finding has rule, path, line, column, symbol, message, severity, actual
and limit. A zero coordinate means unknown. A zero limit means there is no
configurable threshold. Diagnostics go to stderr. Reports can contain source
comments, identifiers and paths; review before sharing.

## Development

Run `bash tests/integration.sh` with Bash, Git, Node and Blood on PATH. It
builds an executable and checks disposable projects, including invalid code,
output safety, threshold equality, Git comparisons and machine-readable reports.
Use [the rule guide](docs/rules.md) for implemented behavior and limitations.
[SPEC.md](SPEC.md) also records design targets that are not yet shipped.

From a source checkout, run `scripts/package.sh` to build a native release
archive and SHA-256 checksum under `dist/`. Pass a new directory to prepare
a second build of the same version. Nothing is installed or published.
The archive contains the executable and documents, not the Blood compiler.
With Blood on PATH, extract the archive, run `./urubu doctor` in its directory,
then pass an explicit project root to `./urubu check`.
