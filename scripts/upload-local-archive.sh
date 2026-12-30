#!/usr/bin/env bash
# Upload a locally built archive to an existing GitHub release and refresh
# SHA256SUMS.txt. Usage: scripts/upload-local-archive.sh TAG [ARCHIVE]
# Without ARCHIVE, scripts/package.sh builds the native archive first.
set -euo pipefail

usage() { echo "usage: $0 TAG [ARCHIVE]" >&2; }
fail() { echo "upload-local-archive: $*" >&2; exit 1; }

if (( $# < 1 || $# > 2 )); then
    usage
    exit 2
fi
tag=$1
archive=${2:-}
[[ $tag == v* ]] || fail "tag must look like vX.Y.Z: $tag"
version=${tag#v}
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "tag must look like vX.Y.Z: $tag"

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

pkg_version=$(sed -n 's/^[[:space:]]*version: *"\([^"]*\)".*/\1/p' package.blood | head -1)
[[ $pkg_version == "$version" ]] ||
    fail "package.blood version $pkg_version does not match $tag"
git rev-parse -q --verify "refs/tags/$tag" >/dev/null ||
    fail "local tag $tag not found"
tag_commit=$(git rev-parse "$tag^{commit}")
head_commit=$(git rev-parse HEAD)
[[ $tag_commit == "$head_commit" ]] ||
    fail "HEAD ($head_commit) is not tag $tag ($tag_commit); checkout the tag before building"
[[ -z $(git status --porcelain) ]] ||
    fail "working tree is not clean; commit or stash changes before building"
command -v gh >/dev/null || fail "gh CLI not found"
gh release view "$tag" >/dev/null 2>&1 ||
    fail "release $tag does not exist yet; wait for the release workflow to finish"

workdir=$(mktemp -d "${TMPDIR:-/tmp}/urubu-upload.XXXXXXXX")
trap 'rm -rf "$workdir"' EXIT

if [[ -z $archive ]]; then
    bash scripts/package.sh "$workdir/build" >/dev/null
    for candidate in "$workdir/build"/urubu-*.tar.gz; do
        archive=$candidate
        break
    done
fi
[[ -f $archive ]] || fail "archive not found: $archive"
archive=$(cd "$(dirname "$archive")" && pwd)/$(basename "$archive")
name=$(basename "$archive")
case "$name" in
    "urubu-$version-"*.tar.gz | "urubu-$version-"*.zip) ;;
    *) fail "archive name '$name' does not match tag $tag" ;;
esac

# Fetch the archives already attached to the release so the refreshed checksum
# file covers every published platform, not just this upload.
mkdir -p "$workdir/release"
gh release download "$tag" --pattern 'urubu-*' --dir "$workdir/release"
cp "$archive" "$workdir/release/$name"
(
    cd "$workdir/release"
    if command -v sha256sum >/dev/null; then
        sha256sum urubu-* >SHA256SUMS.txt
    else
        shasum -a 256 urubu-* >SHA256SUMS.txt
    fi
)
gh release upload "$tag" "$workdir/release/$name" "$workdir/release/SHA256SUMS.txt" --clobber
printf 'Uploaded %s and refreshed SHA256SUMS.txt on %s\n' "$name" "$tag"
