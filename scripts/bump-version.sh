#!/usr/bin/env bash
# Bump Urubu's version across package.blood, main.blood, docs/rules.md,
# site/install.sh and promote CHANGELOG.md's Unreleased section.
#
# Usage: scripts/bump-version.sh X.Y.Z [--date YYYY-MM-DD] [--dry-run]
set -euo pipefail

usage() {
    cat >&2 <<'EOF'
Usage: scripts/bump-version.sh X.Y.Z [--date YYYY-MM-DD] [--dry-run]

Updates version strings in:
  - package.blood
  - main.blood
  - docs/rules.md
  - site/install.sh
  - CHANGELOG.md (promotes ## Unreleased to ## vX.Y.Z — YYYY-MM-DD)
EOF
    exit 2
}

if (( $# < 1 )); then
    usage
fi

version=$1
shift
date_str=$(date +%Y-%m-%d)
dry_run=0

while (( $# > 0 )); do
    case "$1" in
        --date)
            (( $# >= 2 )) || usage
            date_str=$2
            shift 2
            ;;
        --dry-run)
            dry_run=1
            shift
            ;;
        -h|--help)
            usage
            ;;
        *)
            echo "bump-version: unknown argument: $1" >&2
            usage
            ;;
    esac
done

if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "bump-version: expected numeric semver X.Y.Z, got '$version'" >&2
    exit 2
fi
if [[ ! $date_str =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
    echo "bump-version: expected YYYY-MM-DD date, got '$date_str'" >&2
    exit 2
fi

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

python3 - "$version" "$date_str" "$dry_run" <<'PY'
import pathlib
import re
import sys

new_ver, rel_date, dry_flag = sys.argv[1], sys.argv[2], int(sys.argv[3])

def replace_exact(path: pathlib.Path, pattern: str, replacement: str, expected: int, label: str) -> str:
    text = path.read_text(encoding="utf-8")
    updated, count = re.subn(pattern, replacement, text, flags=re.MULTILINE)
    if count != expected:
        sys.exit(f"bump-version: {path}: expected {expected} match(es) for {label}, found {count}")
    return updated

pkg_path = pathlib.Path("package.blood")
pkg_text = pkg_path.read_text(encoding="utf-8")
m = re.search(r'^(\s*version:\s*")([0-9]+\.[0-9]+\.[0-9]+)(")', pkg_text, re.MULTILINE)
if not m:
    sys.exit("bump-version: could not find version in package.blood")
old_ver = m.group(2)
if old_ver == new_ver:
    sys.exit(f"bump-version: package.blood is already at {new_ver}")

updates = {}
updates[pkg_path] = replace_exact(
    pkg_path,
    r'^(\s*version:\s*")[0-9]+\.[0-9]+\.[0-9]+(")',
    rf'\g<1>{new_ver}\g<2>',
    1,
    "package.blood version",
)

main_path = pathlib.Path("main.blood")
main_text = replace_exact(
    main_path,
    r'^(    r#"Urubu )[0-9]+\.[0-9]+\.[0-9]+( \| Blood maintainability checks)$',
    rf'\g<1>{new_ver}\g<2>',
    1,
    "main.blood usage header",
)
main_text, n = re.subn(
    r'^(\s*"version"\s*=>.*"urubu )[0-9]+\.[0-9]+\.[0-9]+(\\n".*,)$',
    rf'\g<1>{new_ver}\g<2>',
    main_text,
    flags=re.MULTILINE,
)
if n != 1:
    sys.exit(f"bump-version: main.blood: expected 1 match for version command, found {n}")
updates[main_path] = main_text

rules_path = pathlib.Path("docs/rules.md")
updates[rules_path] = replace_exact(
    rules_path,
    r'^(# Urubu )[0-9]+\.[0-9]+\.[0-9]+( rule guide)$',
    rf'\g<1>{new_ver}\g<2>',
    1,
    "docs/rules.md heading",
)

install_path = pathlib.Path("site/install.sh")
updates[install_path] = replace_exact(
    install_path,
    r'^(#   URUBU_VERSION\s+version to install \(e\.g\. )[0-9]+\.[0-9]+\.[0-9]+( or v)[0-9]+\.[0-9]+\.[0-9]+(\); default: latest)$',
    rf'\g<1>{new_ver}\g<2>{new_ver}\g<3>',
    1,
    "site/install.sh URUBU_VERSION comment",
)

changelog_path = pathlib.Path("CHANGELOG.md")
changelog = changelog_path.read_text(encoding="utf-8")
if re.search(rf'^## v{re.escape(new_ver)}\b', changelog, re.MULTILINE):
    sys.exit(f"bump-version: CHANGELOG.md already contains ## v{new_ver}")
unreleased = re.search(r'^## Unreleased\n(.*?)(?=^## v[0-9]|\Z)', changelog, re.MULTILINE | re.DOTALL)
if not unreleased:
    sys.exit("bump-version: CHANGELOG.md has no ## Unreleased section")
body = unreleased.group(1).strip()
if not body:
    sys.exit("bump-version: CHANGELOG.md ## Unreleased section is empty; add release notes first")
promoted = f"## Unreleased\n\n## v{new_ver} — {rel_date}\n\n{body}\n\n"
updates[changelog_path] = changelog[:unreleased.start()] + promoted + changelog[unreleased.end():]

if dry_flag:
    print(f"[dry-run] Would bump Urubu {old_ver} -> {new_ver} ({rel_date}) in:")
    for path in updates:
        print(f"  - {path}")
    sys.exit(0)

for path, content in updates.items():
    path.write_text(content, encoding="utf-8")

print(f"Bumped Urubu {old_ver} -> {new_ver} ({rel_date}):")
for path in updates:
    print(f"  - {path}")
PY
