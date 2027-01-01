# Changelog

All notable changes to Urubu are documented here.

## Unreleased

## v0.7.0 — 2027-01-01

- Compiler JSON-shape error messages now include the detected project Blood pin when it is a valid version string, making shape mismatches after toolchain upgrades easier to diagnose.
- Add opt-in M011: modules whose definitions are mostly thin wrappers (replaces the removed blood map --smells wrapper-ratio signal).
- H018 now reports Grant via-chain reroutes (Blood 0.0.29 grant semantics), even when target and authority are unchanged.
- Add opt-in H025: new Blood toolchain pin drift between CI/release workflows and the project pin (manifest or .blood-version). Metadata-only; never dispatches the compiler.
- Accept `toolchain:` pins in historical manifests. Historical compiler runs already force the local toolchain (`BLOOD_TOOLCHAIN=local`, `BLOOD_TOOLCHAIN_AUTO=0`, `--frozen`), so a pin can neither dispatch nor download; pinned projects can now be reviewed and diffed.
- Target Blood **0.0.30** in the manifest pin, CI and release builds. Use Blood 0.0.30 on PATH. No `blood rewrite` syntax migrations were needed for the 0.0.28 → 0.0.30 jump.
- H019/H023 now report adding or removing @sealed on public structs, traits and services (Blood 0.0.29 built-in sealing attribute).

## v0.6.2 — 2026-12-31

- Refactor Urubu internals so `urubu check` on this repository reports 3 remaining public C005 warnings, down from 194 findings. Public signatures, rule IDs and report schemas are unchanged.
- Clear the two H009 complexity regressions in `history/manifest_scan.blood` relative to v0.4.0.

## v0.6.1 — 2026-12-31

- Install the Urubu agent skill alongside the CLI with `URUBU_SKILLS_DIR`. A bare “Use Urubu” reviews local Blood changes or scans the project when there are none.

## v0.6.0 — 2026-12-31

### Review and analysis
- Expand the catalogue from 54 to 62 checks. Existing rule IDs and report schema versions are unchanged.
- Add H019 for public struct and enum changes, H020 for explicit unsafe providers, H021 for Blood lint policy relaxation, H022 for native FFI changes and H023 for trait and service contracts.
- Add A009 provider boundaries, with new violations in H011 and removed restrictions in H015. Add opt-in M010 for discarded stdout failures and H024 for conflicting toolchain pins.
- Support compiler-free H021/H022/H024 selections and `--offline` for scans and queries. Require complete, consistent `deps_total` evidence for dependency graphs.

### Toolchain
- Target Blood **0.0.28** in CI and release builds. Use Blood 0.0.28 on PATH. Compiler reports without `deps_total` are no longer accepted for dependency analysis.
- Use `urubu review --select H021,H022,H024` to inspect lint settings, native inputs and toolchain pins without invoking Blood. Use `--offline` to freeze compiler inputs; `--read-only-store` alone does not prevent downloads.

## v0.5.1 — 2026-12-30

### Documentation
- Clarify H018 manifest authority and historical contract checks on the site.

### Release tooling
- Make the macOS release leg best-effort (`continue-on-error`) so a macOS runner timeout or build failure does not block publishing the other platforms.
- Name local `scripts/package.sh` archives `macos-*` instead of `darwin-*` so they match the release workflow and `site/install.sh`.
- Add `scripts/upload-local-archive.sh` to build or upload a local archive to an existing GitHub release and refresh `SHA256SUMS.txt` across all attached archives.

## v0.5.0 — 2026-12-30

### Toolchain
- Target Blood **0.0.27** in CI, release workflows, documentation and site scan metadata. Urubu's source and compiler JSON adapters need no migration: `blood rewrite --to 0.0.27 --from 0.0.26` reports no changes, and `blood check`, `blood lint`, `blood test` and the integration suites pass on 0.0.27.
- Document and test that H012 compares both `requires` and `ensures` clauses from compiler signatures.
- Use Blood 0.0.27's `deps_total` map field to detect truncated dependency graphs exactly instead of inferring truncation from the requested limit (with a legacy fallback for reports that omit the field).

### History checks
- Add **H018** dependency and grant authority growth for package and workspace manifests: tracks `Dep.caps`, `Dep.allow_ffi`, `Dep.allow_callbacks`, `Grant.caps`, `Grant.allow_ffi` and `Grant.allow_callbacks`, compares effective production/test dependency authority, deduplicates test additions, ignores narrowing/removal/source-only changes, and fails closed on malformed manifests. H018 is manifest-only and needs no compiler evidence.

## v0.4.3 — 2026-12-29

### Documentation
- Update the bundled agent skill (`.agents/skills/urubu/SKILL.md`) for `0.4.x`: document `--read-only-store`, effect-boundary rules (`A008`, `C008`, `H011`, `std.sys.Host` subsumption), non-function `impact` targets and `--changed-since` removals, `v2` cached review snapshots (`--save` working-tree-only note), and post-refactor `urubu review` verification when fixing pre-existing `check`/`hotspots` findings.

## v0.4.2 — 2026-12-29

### Bug fixes
- Handle CRLF line endings in the `impact` declaration-fingerprint test (`query/impact_tests.blood`) so the Windows release build and test suite pass cleanly.

## v0.4.1 — 2026-12-29

### Maintainability
- Deduplicate shared internal helpers (`escape_text`, `finding_severity_rank`, and `query_short_name`) across `core`, `policy`, `history`, `report`, `query`, and `verify`, eliminating all `R003` self-scan findings.
- Eliminate the repeated parallel-compare fallback call (`R005`), all four `A002` fan-out warnings (`repeated_calls`, `compare_contracts`, `cli_run`, `verify_compare`), `C003` decision nesting in `comparison_bodies`, and `C004` function length in `review_save`.
- Bundle internal scan, review, and history comparison parameters into dedicated context structs (`CliAnalysis`, `ReviewPlan`, `CompareTarget`, `HistoryCompareRequest`, `StagedPlan`) and simplify high-complexity analyzers (`snapshot_manifest`, `source_body`, `commented_code`, `dependency_findings`, `parse_policy`) and CLI hotspots (`main.blood` peak cyclomatic complexity 15 → 8; `cli.blood` 15 → 10), reducing Urubu's self-scan findings from 232 to 163 with zero public API changes.

## v0.4.0 — 2026-12-29

### Toolchain and architecture
- Target Blood **0.0.26** in CI and upgrade `.githooks/pre-commit` to run `urubu review --staged --fail-on warning`.
- Modularize Urubu into layered directories (`core`, `policy`, `source`, `compiler`, `history`, `report`, `query`) with `urubu.json` enforcing `A005` module boundaries and `A008` effect boundaries, and split saved-review snapshot logic into `verify_snapshot.blood` and `verify_cache.blood`.

### Effect boundaries and history checks
- Add `A008` configurable effect-boundary rules (`forbid_needs` / `forbid_fails`, including `std.sys.Host` expansion) and opt-in `C008` effect surface breadth metrics.
- Track effect-boundary regressions in `H011` and `H015`.

### Impact and store safety
- Expand `urubu impact` to support non-function targets, nested expansion, `--kind calls|types|traits|impls|all`, and `--changed-since REV` blast-radius reporting for changed definitions and new files.
- Add `--read-only-store` on scan and query commands to forward Blood's `--read-only-store` flag and fail closed on missing or stale stores.

### Performance
- Deduplicate source file reads across compiler outline indexing and lexical analysis.
- Run disjoint live/staged and isolated base-tree compiler passes concurrently via `std.tasks.PoolTasks` on separate stores.
- Embed validated base-tree compiler evidence (`VerifyBaseCache`) in `urubu review --save FILE` snapshots (`schema_version` 2, keyed by `blood --version` and `base.tree`, with full backward compatibility for `schema_version` 1, fail-closed structural and inventory consistency validation, transparent fallback on toolchain mismatch, and automatic omission past the 16 MiB limit).
  - Measured on Apple M4 (`macOS 26.7.3` / Darwin `25.6.0`, `blood 0.0.26`, `git 2.50.1`), `urubu` (`review --save HEAD~1` → `verify --format json`, 3-run median, byte-for-byte identical output): **1955.7 ms → 663.6 ms (−1292.1 ms, −66.1%, 2.95×)** vs `schema_version` 1 fallback; **1954.0 ms → 663.6 ms (2.94×)** vs mismatched `blood_version` fallback. Snapshot size: 1,278,763 bytes (1,061 defs, 22 deps, 5,666 findings).

## v0.3.0 — 2026-12-28

### Review a change
- Run `urubu review` to check for regressions against HEAD, including nonignored new Blood files. Use `--base REV` for a branch comparison or `--staged` for the Git index alone. Warnings and errors trigger the default review gate.
- Save a review with `urubu review --save FILE` before editing. Run `urubu verify FILE` afterwards to see which findings improved, disappeared, stayed the same, appeared or worsened. Verification pins the base tree and rejects changes to policy, baseline, coverage or suppressions.
- Use `urubu impact SYMBOL` to trace callers, tests and entry points. Find related implementations with `urubu similar SYMBOL` or `urubu similar --changed-since REV`.
- Group related findings with `--format grouped` or `--format json-v2`. These two scan formats accept `--limit N` to bound the output while keeping the gate based on all findings. The existing `--format json` contract remains available.

### Ten new history checks
- H008–H011 detect lost production reachability, complex new functions, normalized copies, and new forbidden dependencies or cycles.
- H012–H014 flag public signature changes, wider effect or failure requirements, and removed public APIs.
- H015 reports new suppressions and weaker policy. H016 flags divergence between previously identical bodies. H017 reports new package capabilities.

### Defaults and compatibility
- Project-wide scans now omit M001–M003, M005–M008, H004, H006 and H007 by default. Request them through `--select`, project configuration or focused family commands. `stats` retains M002 and M003 measurements, H004 when churn is requested, and H006 and H007 when comparing revisions.
- The `report` alias and Markdown and HTML formats are deprecated and still supported. Use `check` for ordinary scans and `review` for regressions.
- Historical checks reuse validated compiler reports and bound Git batch writes for large trees.

### Distribution
- Release archives include the CLI guides, updated agent skill, MIT license and security policy. The website now documents review and verification with refreshed scan results.

## v0.2.4 — 2026-12-27

### Added
- Multi-platform installer script at `https://urubu.f-3.xyz/install.sh` (`site/install.sh`) supporting Linux (`x86_64`, `arm64`), macOS (`arm64`), and Windows (`x86_64` under Git Bash, MSYS2, or Cygwin) with `SHA256SUMS.txt` verification and atomic installation to `~/.local/bin`.

### Performance
All measurements taken on Apple M4 (`macOS 25.6.0`, `blood 0.0.25`, `git 2.50.1`) with byte-for-byte identical output verified against `v0.2.3`:

- **Batched historical snapshot reads (`snapshot.blood`)**: Stream historical tree blobs through a single `git cat-file --batch --buffer` process via `std.sys.spawn_io` instead of spawning one `git cat-file` process per file, and cache created parent directories.
  - 180-file workspace `diff HEAD --select H002`: **2648.4 ms → 966.7 ms (−63.5%, 2.74×)**
  - `urubu` (48 files) `diff HEAD~5 . --select H002`: **883.2 ms → 519.2 ms (−41.2%, 1.70×)**
  - `urubu` (48 files) `diff HEAD~5 . --compare`: **2022.7 ms → 1512.1 ms (−25.2%, 1.34×)**
- **Batched changed-file growth reads (`history.blood`)**: Batch prior-blob lookups in `history_changes` through one `git cat-file --batch --buffer` process when more than one modified or renamed `.blood` file is compared.
  - `urubu diff HEAD~40 .` (28 changed `.blood` files): **583.2 ms → 338.0 ms (−42.0%, 1.73×)**
- **Clone and similarity buffer optimizations (`source_clones.blood`, `source_similarity.blood`, `source_calls.blood`)**: Build `exact_body_key`, `renamed_body_key`, and `repeated_calls` keys in pre-sized/reused `std.bytes.Bytes` buffers instead of per-token string interpolations; replace the intermediate token hash vector in `token_grams` with a 4-register sliding window and pre-sized output; replace the heap `Set<u64>` in `gram_anchors` with a 4-bit `u8` mask.
  - 180-file workspace `check`: **−24.7% heap allocations** (271.3K → 204.4K), **−18.9% Urubu CPU instructions**, **696.0 ms → 680.9 ms (−2.2% end-to-end)**
- **Byte-slice lexer and token pre-sizing (`source_lexer.blood`)**: Borrow source bytes once (`let b: [u8] = s`), skip ASCII whitespace inline, use SIMD `std.bytes.find_byte` for line comments and raw strings, count UTF-8 scalar columns via `(c & 0xC0) != 0x80`, and pre-size `scan.tokens` capacity.
  - 180-file workspace `check`: **−28.8% total heap bytes** (337.4 MiB → 240.2 MiB; `source_scan` push reallocations 233.2 MiB → 2.9 MiB)
- **Streaming `fn` declaration line scanner (`compiler.blood`, `source_lexer.blood`)**: Replace full `source_scan(text)` in `analyze_outline` with streaming `scan_fn_lines`, avoiding token and comment vector allocations when indexing outline line numbers.
  - 180-file workspace `check`: **−21.3% total heap bytes** (337.4 MiB → 265.5 MiB)

### Documentation & Site
- Updated `site/` (`index.html` and `scan-data.js`) to Urubu `0.2.4` with live scan results, refreshed complexity/finding/hotspot tables, and install instructions.

## v0.2.3 — 2026-12-27
- CI: build macOS release artifacts on `macos-15`.

## v0.2.2 — 2026-12-27
- CI: extract Windows Blood release archive with `7z`.

## v0.2.1 — 2026-12-27
- Refactored internal analysis helpers across `compiler`, `history`, `maintain`, `abstraction`, `dead`, `dead_chains`, and `dependency` to reduce function complexity and improve modularity, with expanded unit test coverage.

## v0.2.0 — 2026-12-27
- Initial public release with 41 rules across dead code (`D`), complexity (`C`), duplication (`R`), architecture (`A`), smells (`M`), and Git history (`H`), plus human/JSON/SARIF/Markdown/HTML reports, baselines, historical comparisons, local packaging, and GitHub release workflow.
