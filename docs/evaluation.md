# Developer evaluation suite

`tests/evaluation` is a 50-case regression harness for Urubu's historical
review checks. It runs real `urubu review` processes against disposable Blood
packages. It is a developer tool, not part of `blood test`, and it never runs
the analyzed application or its tests.

## Run

From the repository root:

```sh
node tests/evaluation/evaluate.mjs --urubu /path/to/urubu
node tests/evaluation/evaluate.mjs --urubu /path/to/urubu --json /tmp/urubu-eval.json
node tests/evaluation/evaluate.mjs --urubu ./urubu --group core --group contracts
node tests/evaluation/evaluate.mjs --list
node --test tests/evaluation/*.test.mjs
```

Without `--urubu`, the harness builds this checkout into its temporary
directory first. The binary must advertise `review`; there is no `diff` or
`check` fallback. A binary that lacks a case's selected rule fails that
analysis rather than silently skipping the case. Use `--group` to run a
subset against a partially integrated binary.

Other options: `--json -` writes only the machine report to stdout,
`--keep` retains the temporary packages, and `--group NAME` is repeatable.
Group names are `core`, `reachability`, `clones`, `contracts`, `boundaries`,
`untracked`, `policy-code`, `policy-relax`, `policy-tighten`, and `workspace`.
The catalogue must contain exactly 50 cases; the harness exits 2 if it drifts.

## Isolation and command safety

Each case gets its own temporary package and Git repository. The harness
writes the base files, creates a private fixture commit, writes the changed
files, and invokes:

```text
urubu review --base HEAD --select RULES --format json
```

The executable and every argument are passed as an argv array with
`spawnSync`; no shell is used and project paths are never interpolated into a
command string. Fixture paths are relative and `..` is rejected. Inherited
`GIT_DIR`, `GIT_WORK_TREE`, `GIT_INDEX_FILE`, `GIT_OBJECT_DIRECTORY`, and
`GIT_COMMON_DIR` are removed, and system Git config is disabled. The temporary
root includes a space to exercise argv/path handling.

Urubu performs its normal compiler collection. This can update Blood's
project store, but it does not edit fixture source or run the fixture
application or tests. Temporary packages are removed unless `--keep` is set.
Fixture commits exist only in those private temporary directories.

## Exact result contract

The adapter accepts only flat schema v1:

* `schema_version` must be `1`, `findings` must be an array, and `count` must
  equal its length.
* Every finding must have string `rule`, `path`, `symbol`, `message`, and
  `severity`, plus nonnegative integer `line`, `column`, `actual`, and `limit`.
  Missing or malformed fields are an analysis error, not a clean result.
* Grouped/v2 reports and malformed JSON are rejected.

Review exit 0 or 1 is a completed analysis (1 means the gate fired). Exit 2 or
any other status, malformed output, or an exit-1 empty report is an analysis
failure. The harness exits 2 for these failures.

Expected findings are matched as an exact multiset, using maximum bipartite
matching rather than one-way containment. A match requires rule and symbol
(or a documented set of exact symbols such as H011 cycle order), and may also
require path, message context, measurement presence, and location. One
diagnostic cannot satisfy two expected findings, and duplicate diagnostics
remain unexpected. Consequences:

* a missing expected finding is a false negative and exits 1;
* any unexpected finding, including one in a neutral case, is a false
  positive and exits 1;
* a neutral case passes only with zero findings;
* location mismatches are reported separately but do not change TP/FP/FN.

Most symbol-level expectations check path and line; H002/H015 checks also
check column where meaningful. H011 path-level cycles/boundaries, H014's
zero line, H017, and policy-file H015 use `location: false` because zero is
the contract's "unknown" location. H015 inline suppressions report the target
function line, which is the line asserted here.

## Metrics

The summary and `--json` report include:

* expected pairs, TP, FP, FN, precision (`TP/(TP+FP)`), and recall
  (`TP/(TP+FN)`), both overall and per rule; a zero denominator is `n/a`;
* neutral-case count and how many neutral cases produced false positives;
* matched-location checks and their pass rate;
* stdout/stderr bytes, finding count, and bytes per finding;
* total latency, mean latency per case, p50, and p95;
* per-case exit status, schema version, bytes, latency, and analysis error;
* `cliChecks`: `review --base HEAD~999` and `--select H999` must exit 2 with
  empty stdout and a diagnostic on stderr.

Latency covers only the `urubu review` process, not fixture setup, Git, or a
build. It is the sum of 50 separate process/compiler runs, not a single-scan
benchmark, and varies with machine load. No latency threshold is enforced.

## Coverage

| Group | Cases | Focus |
| --- | ---: | --- |
| core | 9 | H001 growth and exact +3 boundary; H002 exact clone and move; H003 new/pre-existing dead code; neutral refactor |
| reachability | 5 | H008 production-to-test; H003 in an unchanged file; H014 public versus private removal |
| clones | 6 | H010 normalized clone, literal-change boundary; H016 divergence/rewrite; clone removal |
| contracts | 8 | H012 parameters, ownership, result, formatting; H013 needs/fails widening/narrowing; H017 capability addition |
| boundaries | 5 | H011 new/existing/broken cycles and forbidden versus allowed dependency |
| untracked | 5 | Review-only H003/H009/H002/H010 untracked coverage; ignored file |
| policy-code | 5 | H015 new directive; strings, movement, removal, missing reason |
| policy-relax | 2 | H015 aggregate relaxation and a directive in a newly excluded path |
| policy-tighten | 1 | H015 ignores stronger policy |
| workspace | 4 | Library H008/H014/H012 and capability removal/dead-code neutrality |

The policy relaxation case expects the complete set of H015 findings for one
configuration change (C001 combined severity/limit, C002 disabled, M008
severity, the unmatched `legacy/**` exclude, and the removed boundary). This
avoids duplicate fixtures for the same configuration delta.

## Interpreting results

Run all 50 cases against a single build. The catalogue contains 31 expected
findings and 24 neutral changes. A passing run matches every expected finding
and produces no unexpected findings. Check the location score separately.
Each case selects the rule IDs under test, so this suite measures those
specific checks. Use the full review and integration suites to exercise
interactions among rules.

## Limitations

These curated changes cannot predict accuracy across arbitrary projects.
The suite does not cover H004-H007 churn or growth, ordinary checks, JSON v2,
baseline filtering, SARIF, HTML, Markdown or remote dependencies. H016
has two fixture boundaries. H015 expectations depend on function-context
symbols and directive target lines.
