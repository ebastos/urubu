#!/usr/bin/env bash
# Pre-release verification gate for Urubu.
# Checks version consistency, toolchain alignment, native build/tests/lint,
# self-check, all integration suites, 50-case evaluation, and archive layout.
#
# Usage: scripts/release-check.sh [--skip-eval] [--allow-dirty]
set -euo pipefail

skip_eval=0
allow_dirty=0

while (( $# > 0 )); do
    case "$1" in
        --skip-eval) skip_eval=1; shift ;;
        --allow-dirty) allow_dirty=1; shift ;;
        -h|--help)
            echo "Usage: scripts/release-check.sh [--skip-eval] [--allow-dirty]" >&2
            exit 0
            ;;
        *)
            echo "release-check: unknown option: $1" >&2
            exit 2
            ;;
    esac
done

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

if (( ! allow_dirty )); then
    dirty=$(git status --porcelain)
    if [[ -n "$dirty" ]]; then
        echo "release-check: working tree is not clean (commit changes or pass --allow-dirty):" >&2
        echo "$dirty" >&2
        exit 1
    fi
fi

echo "==> 1/7 Native check, lint, tests, and build"
blood check
blood lint
blood test
blood build -o urubu

echo "==> 2/7 Version, toolchain, and rule-count consistency"
python3 - <<'PY'
import json
import pathlib
import re
import subprocess
import sys

def fail(msg: str) -> None:
    sys.exit(f"release-check: {msg}")

pkg = pathlib.Path("package.blood").read_text(encoding="utf-8")
m = re.search(r'^\s*version:\s*"([0-9]+\.[0-9]+\.[0-9]+)"', pkg, re.MULTILINE)
if not m:
    fail("could not find version in package.blood")
ver = m.group(1)

cli_ver = subprocess.run(["./urubu", "--version"], check=True, capture_output=True, text=True).stdout.strip()
if cli_ver != f"urubu {ver}":
    fail(f"./urubu --version returned '{cli_ver}', expected 'urubu {ver}'")

cli_help = subprocess.run(["./urubu", "--help"], check=True, capture_output=True, text=True).stdout.splitlines()[0]
if not cli_help.startswith(f"Urubu {ver} "):
    fail(f"./urubu --help header '{cli_help}' does not match Urubu {ver}")

rules_md = pathlib.Path("docs/rules.md").read_text(encoding="utf-8")
if not rules_md.startswith(f"# Urubu {ver} rule guide\n"):
    fail(f"docs/rules.md heading does not match Urubu {ver}")

changelog = pathlib.Path("CHANGELOG.md").read_text(encoding="utf-8")
if not re.search(rf'^## v{re.escape(ver)} — [0-9]{{4}}-[0-9]{{2}}-[0-9]{{2}}$', changelog, re.MULTILINE):
    fail(f"CHANGELOG.md missing dated heading '## v{ver} — YYYY-MM-DD'")

rules_out = subprocess.run(["./urubu", "rules"], check=True, capture_output=True, text=True).stdout
rule_count = len([l for l in rules_out.splitlines() if l.strip()])
if f"lists the {rule_count} implemented checks" not in rules_md:
    fail(f"docs/rules.md does not advertise {rule_count} implemented checks")

site_html = pathlib.Path("site/index.html").read_text(encoding="utf-8")
for snippet in (
    f"<title>Urubu {ver} ",
    f">urubu {ver}</a>",
    f"URUBU_VERSION={ver}</code>",
    f"releases/tag/v{ver}",
    f"rules <strong>{rule_count}</strong>",
    f"<h2>{rule_count} implemented checks</h2>",
):
    if snippet not in site_html:
        fail(f"site/index.html missing expected release snippet: {snippet}")

scan_raw = pathlib.Path("site/scan-data.js").read_text(encoding="utf-8").strip()
scan = json.loads(scan_raw.removeprefix("window.URUBU_SCAN = ").rstrip(";"))
if scan.get("urubu") != ver:
    fail(f"site/scan-data.js urubu={scan.get('urubu')!r}, expected {ver!r}")

blood_raw = subprocess.run(["blood", "--version"], check=True, capture_output=True, text=True).stdout.strip()
bm = re.search(r"blood\s+([0-9]+\.[0-9]+\.[0-9]+)", blood_raw)
if not bm:
    fail(f"could not parse blood version from '{blood_raw}'")
blood_ver = bm.group(1)
for wf in (".github/workflows/ci.yml", ".github/workflows/release.yml"):
    text = pathlib.Path(wf).read_text(encoding="utf-8")
    if blood_ver not in text:
        fail(f"{wf} does not pin Blood {blood_ver}")
if scan.get("blood") != blood_ver:
    fail(f"site/scan-data.js blood={scan.get('blood')!r}, expected {blood_ver!r}")

print(f"OK: Urubu {ver}, Blood {blood_ver}, {rule_count} rules consistent across code, docs, workflows, and site.")
PY

echo "==> 3/7 Self-health architecture and effect boundary check"
./urubu check . --read-only-store --select A001,A004,A005,A006,A008,A009,M004 --fail-on warning

echo "==> 4/7 Integration test suites"
bash tests/integration.sh
bash tests/advanced.sh
bash tests/authority.sh
node tests/blood028.mjs
bash tests/impact.sh
bash tests/similar.sh

echo "==> 5/7 Evaluation unit tests"
node --test tests/evaluation/*.test.mjs

if (( ! skip_eval )); then
    echo "==> 6/7 Full 50-case evaluation harness"
    node tests/evaluation/evaluate.mjs --urubu ./urubu
else
    echo "==> 6/7 Full 50-case evaluation harness (skipped via --skip-eval)"
fi

echo "==> 7/7 Release archive dry-run"
tmp_pkg=$(mktemp -d "${TMPDIR:-/tmp}/urubu-release-check.XXXXXXXX")
trap 'rm -rf "$tmp_pkg"' EXIT
bash scripts/package.sh "$tmp_pkg"
archive=$(ls "$tmp_pkg"/urubu-*.tar.gz)
listing=$(tar -tzf "$archive")
for required in "/urubu" "/README.md" "/SPEC.md" "/CHANGELOG.md" "/LICENSE.md" "/SECURITY.md" "/.agents/skills/urubu/SKILL.md" "/docs/rules.md" "/docs/effects.md"; do
    if ! printf '%s\n' "$listing" | grep -qF "$required"; then
        echo "release-check: archive missing required entry '$required'" >&2
        exit 1
    fi
done
if printf '%s\n' "$listing" | grep -qF "urubu-release"; then
    echo "release-check: maintainer skill urubu-release leaked into release archive!" >&2
    exit 1
fi
if printf '%s\n' "$listing" | grep -qF "advanced-plan.md"; then
    echo "release-check: internal advanced-plan.md leaked into release archive!" >&2
    exit 1
fi

ver=$(sed -n 's/^[[:space:]]*version: *"\([^"]*\)".*/\1/p' package.blood)
bash tests/install-skill.sh "$archive" "$ver"
echo ""
echo "PASS: Urubu v$ver is ready to tag and release."
if git rev-parse -q --verify "refs/tags/v$ver" >/dev/null; then
    echo "Note: local tag v$ver already exists ($(git rev-parse --short "v$ver"))."
else
    echo "Next: git tag -a v$ver -m \"Urubu $ver\" && git push origin main v$ver"
fi
