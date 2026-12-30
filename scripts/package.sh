#!/usr/bin/env bash
# Build a native, local distribution. Usage: scripts/package.sh [OUTPUT_DIR]
set -euo pipefail
if (( $# > 1 )); then
    echo "usage: $0 [OUTPUT_DIR]" >&2
    exit 2
fi
root=$(cd "$(dirname "$0")/.." && pwd)
out=${1:-"$root/dist"}
mkdir -p "$out"
out=$(cd "$out" && pwd)
cd "$root"

version=$(sed -n 's/^[[:space:]]*version: *"\([^"]*\)".*/\1/p' package.blood)
if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "expected one numeric x.y.z version in package.blood" >&2
    exit 1
fi
case "$(uname -s)" in
    Linux) os=linux ;;
    Darwin) os=macos ;;
    *)
        echo "unsupported operating system: $(uname -s)" >&2
        exit 1
        ;;
esac
case "$(uname -m)" in
    x86_64 | amd64) arch=x86_64 ;;
    arm64 | aarch64) arch=arm64 ;;
    *)
        echo "unsupported architecture: $(uname -m)" >&2
        exit 1
        ;;
esac
# Match the platform names used by the release workflow and site/install.sh.
name="urubu-$version-$os-$arch"
archive="$name.tar.gz"
for file in "$archive" "$archive.sha256"; do
    if [[ -e "$out/$file" || -L "$out/$file" ]]; then
        echo "refusing to overwrite $out/$file" >&2
        exit 1
    fi
done

# Stage on the destination filesystem so hard links publish only complete
# files and cannot replace an existing artifact, even with concurrent builds.
stage=$(mktemp -d "$out/.urubu.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/$name/docs"
mkdir -p "$stage/$name/.agents/skills/urubu"
cp .agents/skills/urubu/SKILL.md "$stage/$name/.agents/skills/urubu/"
blood build --release -o "$stage/$name/urubu"
cp README.md SPEC.md CHANGELOG.md LICENSE.md SECURITY.md "$stage/$name/"
# Ship every supported guide; advanced-plan.md is an internal planning note.
find docs -maxdepth 1 -type f -name '*.md' ! -name 'advanced-plan.md' \
    -exec cp {} "$stage/$name/docs/" \;
cd "$stage"
COPYFILE_DISABLE=1 tar -czf "$archive" "$name"
if command -v sha256sum >/dev/null; then
    sha256sum "$archive" >"$archive.sha256"
else
    shasum -a 256 "$archive" >"$archive.sha256"
fi
ln "$archive" "$out/$archive"
ln "$archive.sha256" "$out/$archive.sha256"
printf '%s\n' "$out/$archive" "$out/$archive.sha256"
