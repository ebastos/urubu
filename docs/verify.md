# Save and verify a review

`urubu review --save FILE` runs the ordinary working-tree review and writes a
new versioned snapshot for later verification. `urubu verify FILE [PATH]`
reruns that review and reports whether findings were resolved, improved,
unchanged, introduced or worsened.

```sh
urubu review --save review.json
urubu verify review.json
urubu review --base HEAD~1 --save review.json
urubu verify review.json path/to/package --format json
```

`--save` is valid only for `review`, and the destination must be a new file, not
`-`. It cannot name a Blood source, `urubu.json`, the configured report output,
the baseline, or an explicit configuration file. Existing files are never
overwritten. `--save` is not supported with `--staged`: a snapshot records the
working-tree review scope, not an index state. Save a new snapshot after
changing the base, policy, baseline or scope.

## Snapshot contents

The saved JSON has `schema_version` 1 and `kind` `urubu.review`. It is a
presentation-independent record, not a rendered report. It contains:

* the requested base revision and the immutable Git tree resolved once;
* the gate and enabled historical rule list;
* `--select`, `--ignore`, `--severity` and the effective configuration text;
* the baseline path and exact baseline text, when one was used;
* sorted source coverage and suppression fingerprints;
* findings identified by rule, path and symbol, with severity, actual and
  limit. Line, column and message are deliberately excluded from identity.

Suppression fingerprints use the complete token sequence on the directive's
target line plus the name of the containing function, length-prefixed so the
encoding is unambiguous. Line numbers and columns are not stored, so moving
code does not by itself invalidate a snapshot. A suppression target whose
full token line and containing definition occur more than once in a file is
rejected as ambiguous: moving the directive between those identical targets
could otherwise look unchanged. Identical lines in different functions are
distinguished by the definition name.
The snapshot is limited to 16 MiB. Snapshots contain paths, identifiers and
policy/baseline text; review them before sharing.

## Verification

`verify FILE [PATH]` uses the snapshot's base tree, policy, baseline and gate.
The optional `PATH` replaces the saved root; otherwise the saved root is used.
The pinned tree is resolved as a tree object in that repository, so moving the
original branch does not change the comparison.

Before comparing, verify requires the current configuration, baseline,
coverage and suppressions to match the snapshot exactly. A change produces
exit 2 and a diagnostic instead of a misleading improvement. Coverage is the
review scope (tracked paths plus nonignored untracked sources) intersected
with files that exist now, so a tracked deletion is reported as coverage drift
rather than a source read failure. Compiler inputs `package.lock` and
`blood-lint.json` remain covered while present. Current findings
must also retain the saved severity and limit; a policy-shaped change is an
error. This keeps policy, suppression, baseline and coverage drift from
masquerading as fixes.

Findings are matched by stable identity across the whole review scope, not by
their position in a diff. H003, H008 and future historical rules can therefore
report an unchanged file when a caller is removed. Rules with zero measures
remain unchanged unless the finding appears or disappears.

Human output lists the counts and each status. JSON output is a v1 object with
`kind` `urubu.verify`, the pinned base, gate, `gate_reached`, `count`,
`counts` and a `findings` array. `resolved` means the old finding is absent;
`introduced` means a new identity; `improved` and `worsened` compare actual
measurements; `unchanged` means the same identity and measurement.

## Unsupported combinations and failures

`verify` rejects `--staged`, `--read-only-store`, `--save`, `--base`, `--changed-since`, `--compare`,
`--select`, `--ignore`, `--severity`, `--config`, `--baseline`, an explicit
`--fail-on`, and formats other than human and JSON. The saved snapshot already
pins those inputs.

Malformed or unsupported saved files, snapshots with no enabled rules,
missing bases or blobs, changed policy, baseline, coverage or suppressions,
ambiguous or repeated suppression targets, ambiguous finding identities and
analysis failures exit 2 with no machine-readable stdout. Verify never writes
source or policy, never overwrites the snapshot, and never runs the target
application or its tests.

## Exit codes

* **0**: verification completed and the saved gate was not reached;
* **1**: the saved gate was reached;
* **2**: usage, validation, drift, Git, compiler or I/O failure.

## H015 policy self-audit

A saved review records the H015 self-audit when the base policy enabled H015
but the current configuration disables it or lowers it below warning. Verify
rechecks that plan against the pinned base configuration before comparing
findings, so a saved H015 finding cannot disappear by treating the current
`off` setting as authoritative. A base policy that already disabled H015 keeps
it disabled for both save and verify.
