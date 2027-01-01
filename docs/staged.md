# Reviewing the Git index

`urubu review --staged` compares the **stage-zero Git index** with a base
revision. It is the index-based form of `urubu review`; it does not review the
working tree.

```sh
urubu review --staged
urubu review --staged --base HEAD~1
urubu review --staged --format json
urubu review path/to/package --staged --select H001,H003
```

`--staged` is valid only on `review`. The base defaults to `HEAD`, and
`--base` accepts one ordinary Git revision, not a range. Review reports only
enabled historical regression rules from the shared `historical_ids()`
family, with the review default gate of `warning`. All ordinary report, policy
and output options still apply. `--save` is not supported for staged reviews,
because a saved snapshot records the working-tree review scope.

Grouped and `json-v2` reports mark coverage as index-only: `tracked_only` is
true and `untracked_included` is false. The coverage notes identify the
stage-zero index rather than a working-tree review.

## What is evaluated

The current side is a private temporary snapshot of the index:

* tracked files staged for commit, including staged additions and deletions;
* the staged `urubu.json` at the review root, unless `--config` is given;
* source text and suppression comments from the index;
* compiler `map --outline --deps` and `lint --dead` data collected from that
  snapshot, never from the working tree, when compiler evidence is needed.

For a metadata-only comparison, run
`urubu review --staged --select H021,H022,H024,H025 --fail-on info`.
This reads staged lint settings, manifests and the root `.blood-version`
as data without invoking Blood. H025-selected staged reviews also materialize
tracked direct-child `.github/workflows/*.yml` and `*.yaml` files into the
snapshot. It can inspect native settings and pins that a compiler-backed
snapshot would refuse. Git path, mode, blob and size checks still apply.

Unstaged edits, untracked files and ignored files are not part of the index
review. A partially staged file is evaluated at its staged content. A file
added with intent-to-add has no staged content, so its index blob is empty.
Sparse-checkout and skip-worktree bits do not remove entries from the index
inventory.

The base is resolved to one immutable tree in the original repository. The
original repository is also used for index inventory, blob reads and
`git diff --cached` rename detection. The base tree is materialized through
the same bounded snapshot machinery as other historical comparisons.

`--select` and `--ignore` apply as usual. H003 and H008 can still be reported
in an unchanged index path when a staged edit removes its last production
caller. H001, H003 and H008 need matching package identity and executable
status; H002 alone reads source tokens without historical typechecking.

## Policy, configuration and baselines

Without `--config`, the root `urubu.json` is read from the index snapshot.
A broken or different unstaged `urubu.json` therefore cannot change a staged
review. With `--config FILE`, the explicit file is read from the filesystem
as for other commands; it is not looked up in the index. `--baseline FILE`
is likewise an explicit filesystem input. Use the same policy for the base
and index when interpreting regressions.

Exclusions and per-line `// urubu:ignore` directives are taken from the
staged policy and staged source text.

## Safety and failure behavior

The implementation uses argument-vector Git commands only. It reads
`git ls-files --stage -z` and object data through `git cat-file`; it does not
run `git checkout`, invoke a shell, apply clean/process filters, write a tree,
or touch the index, Git refs or working tree. Index reads use
`--no-optional-locks`, and historical tree reads use the existing bounded
snapshot reader. The staged rename listing is bounded to 8 MiB as well.

The command refuses, with exit 2 and no machine-readable stdout:

* unmerged index entries (stages 1, 2 or 3);
* symlinks, gitlinks/submodules and other non-regular entries;
* unsafe or ambiguous paths and input names;
* a root with no staged `package.blood` or `workspace.blood`;
* missing or invalid staged blobs, incomplete Git metadata, or an unsafe
  manifest;
* more than 4,096 staged inputs, more than 4 MiB per input, or more than
  64 MiB combined; the index listing is bounded to 8 MiB.

Temporary source and compiler-store directories are removed on success and
failure. A cleanup failure is reported and exits 2; it is never treated as a
clean result. Both the current staged compiler run and the historical base
compiler run pass `--db ../urubu-store`, resolved inside the private snapshot
parent; neither can read or update the live checkout's store. When parallel
tasks are available, the staged snapshot and isolated base-tree compiler runs
execute concurrently on those separate stores. Urubu never runs
the target application or its tests.

## Exit codes

* **0**: no enabled historical regression finding at or above the gate;
* **1**: the gate was reached;
* **2**: usage, configuration, Git, compiler, validation or cleanup failure.

See [comparison limits](rules.md#comparison-limits) for the shared manifest
and historical-tree restrictions.
## Policy self-audit

`review --staged` resolves H015's old enablement from the base tree in the
original repository, then reads the staged policy and index paths. A staged
`H015: off` or lower severity therefore cannot hide H015's own policy
findings, while an H015 that was already off in the base remains disabled.
The audit uses only the index snapshot for current source and policy; it does
not invoke Git in the temporary directory and does not read untracked files.
