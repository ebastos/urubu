# Changelog

All notable changes to Urubu are documented here.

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
