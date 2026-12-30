---
name: urubu-release
description: Cut, verify, and publish a new Urubu release (e.g., 0.4.0, 0.5.0). Use whenever the user asks to cut a release, bump the Urubu version, prepare a release commit, refresh site scan data for a release, tag vX.Y.Z, or automate/verify the Urubu release checklist.
---

# Cut an Urubu Release

Maintainer-only workflow for cutting a new `vX.Y.Z` release of Urubu from `/Users/main/src/urubu`. This skill stays repo-local (`.agents/skills/urubu-release/`) and is excluded from end-user release archives.

## Prerequisites

- Clean `main` working tree (`git status --short` empty).
- Target Blood toolchain on `PATH` (`blood -V`) matching `.github/workflows/ci.yml` and `.github/workflows/release.yml`.
- Non-empty `## Unreleased` section in `CHANGELOG.md` summarizing everything since the last tag.
- Never `git push`, publish a GitHub release, or run `npm run deploy` without explicit user confirmation.

## Release Procedure

### 1. Review `CHANGELOG.md` and diff since last tag

```sh
last_tag=$(git describe --tags --abbrev=0)
git log --oneline "$last_tag"..HEAD
```

Confirm `CHANGELOG.md` under `## Unreleased` covers every user-facing feature, rule, CLI flag, breaking/schema change, and measured performance win. Confirm `README.md`, `SPEC.md`, `docs/*.md`, and `.agents/skills/urubu/SKILL.md` match the shipped behavior.

### 2. Bump version and promote changelog

Run the deterministic bump script (pass `--dry-run` first if you want to preview):

```sh
bash scripts/bump-version.sh X.Y.Z
```

This atomically updates:
- `package.blood` (`version`)
- `main.blood` (usage header and `version` command)
- `docs/rules.md` (heading)
- `site/install.sh` (`URUBU_VERSION` example comment)
- `CHANGELOG.md` (promotes `## Unreleased` to `## vX.Y.Z — YYYY-MM-DD` and adds a fresh empty `## Unreleased`)

Build and commit the release prep:

```sh
blood build -o urubu
git add package.blood main.blood docs/rules.md site/install.sh CHANGELOG.md
git diff --cached --check
git commit -m "release: prepare Urubu X.Y.Z"
```

### 3. Refresh site scan data and editorial copy

Run the site refresh script against the release prep commit:

```sh
python3 scripts/refresh-site.py --urubu ./urubu
```

This regenerates `site/scan-data.js` (Urubu + sibling `../blood-procnet` scans) and updates every mechanical version, Blood version, rule count, scan commit, date, C001 bucket table, findings-by-rule table, top-8 C001 table, and hotspots block in `site/index.html`.

Then review `site/index.html` editorial sections and update them if the release added or changed:
- New rule `<article>` cards in `#rule-list` and opt-in / stats paragraphs.
- New commands or flags in `#commands` and `#review`.
- Configuration examples (e.g. `urubu.json`) and guide links in `#limits`.

Commit the site update:

```sh
git add site/scan-data.js site/index.html
git diff --cached --check
git commit -m "docs(site): publish X.Y.Z ... and fresh scan results"
```

### 4. Run the full pre-release gate

```sh
bash scripts/release-check.sh
```

This verifies:
1. `blood check`, `blood lint` (0 findings), `blood test`, and `blood build -o urubu`.
2. Version, Blood toolchain, and rule-count consistency across `package.blood`, `./urubu --version`, `./urubu --help`, `docs/rules.md`, `CHANGELOG.md`, `site/index.html`, `site/scan-data.js`, and `.github/workflows/{ci,release}.yml`.
3. Self-health check (`./urubu check . --read-only-store --select A001,A004,A005,A006,A008,M004 --fail-on warning`).
4. All 4 shell integration suites (`integration.sh`, `advanced.sh`, `impact.sh`, `similar.sh`).
5. Evaluation unit tests (`node --test tests/evaluation/*.test.mjs`) and the full 50-case harness (`node tests/evaluation/evaluate.mjs --urubu ./urubu`).
6. Release archive dry-run via `scripts/package.sh` (confirming all required docs/files are bundled and neither `urubu-release` nor `advanced-plan.md` leaks into the archive).

Fix any failure before tagging.

### 5. Create annotated tag locally

Build the tag message from the `CHANGELOG.md` highlights and create an annotated tag on the final release commit:

```sh
git tag -a vX.Y.Z -m "Urubu X.Y.Z

<concise highlights from CHANGELOG.md>"
```

### 6. Publish (requires explicit user confirmation)

Only after the user confirms pushing and/or deploying:

```sh
git push origin main vX.Y.Z
```

Pushing `vX.Y.Z` triggers `.github/workflows/release.yml`, which builds native archives for Linux (`x86_64`, `arm64`), macOS (`arm64`), and Windows (`x86_64`) and publishes them with `SHA256SUMS.txt` on GitHub Releases. Monitor with `gh run list --workflow release.yml --limit 3`.

The macOS build is best-effort and may time out without blocking the release. If the published release lacks `urubu-X.Y.Z-macos-arm64.tar.gz`, check out the tag on an Apple silicon Mac and run (with user confirmation, since it publishes):

```sh
bash scripts/upload-local-archive.sh vX.Y.Z
```

It builds the archive from the clean tag checkout, uploads it to the existing release, and refreshes `SHA256SUMS.txt` to include every attached archive. Pass an archive path as a second argument to upload a prebuilt one.

To publish the updated `urubu.f-3.xyz` site after the GitHub release is live (requires user confirmation):

```sh
npm run deploy
```
