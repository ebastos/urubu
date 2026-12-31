#!/bin/sh
# Urubu installer: https://urubu.f-3.xyz/install.sh
#
#   curl -fsSL https://urubu.f-3.xyz/install.sh | sh
#
# Environment:
#   URUBU_VERSION      version to install (e.g. 0.6.0 or v0.6.0); default: latest
#   URUBU_INSTALL_DIR  install directory; default: $HOME/.local/bin
#   URUBU_SKILLS_DIR   optional harness skills root; installs urubu/SKILL.md
#
# Supported: linux-x86_64, linux-arm64, macos-arm64, windows-x86_64 (Git Bash/MSYS2/Cygwin).
set -eu

REPO="ebastos/urubu"
GITHUB="https://github.com/${REPO}"

say() { printf 'urubu-install: %s\n' "$*" >&2; }
die() { say "error: $*"; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"; }

fetch() { # fetch URL DEST
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --retry 3 -o "$2" "$1"
    elif command -v wget >/dev/null 2>&1; then
        wget -q -O "$2" "$1"
    else
        die "need curl or wget"
    fi
}

latest_tag() {
    # Follow the /releases/latest redirect; avoids GitHub API rate limits.
    if command -v curl >/dev/null 2>&1; then
        url=$(curl -fsSLI -o /dev/null -w '%{url_effective}' "${GITHUB}/releases/latest")
    else
        url=$(wget -S --spider "${GITHUB}/releases/latest" 2>&1 | sed -n 's/^ *[Ll]ocation: *//p' | tail -1)
    fi
    tag=${url##*/tag/}
    tag=$(printf '%s' "$tag" | tr -d '\r\n')
    case "$tag" in v*) printf '%s' "$tag" ;; *) die "could not determine latest release" ;; esac
}

detect_platform() {
    os=$(uname -s)
    arch=$(uname -m)
    case "$os" in
        Linux) os=linux ;;
        Darwin) os=macos ;;
        MINGW* | MSYS* | CYGWIN*) os=windows ;;
        *) die "unsupported operating system: $os" ;;
    esac
    case "$arch" in
        x86_64 | amd64) arch=x86_64 ;;
        aarch64 | arm64) arch=arm64 ;;
        *) die "unsupported architecture: $arch" ;;
    esac
    # Rosetta reports x86_64 on Apple silicon.
    if [ "$os" = macos ] && [ "$arch" = x86_64 ] &&
        [ "$(sysctl -n sysctl.proc_translated 2>/dev/null || echo 0)" = 1 ]; then
        arch=arm64
    fi
    p="${os}-${arch}"
    case "$p" in
        linux-x86_64 | linux-arm64 | macos-arm64 | windows-x86_64) printf '%s' "$p" ;;
        *) die "no prebuilt binary for $p; build from source: ${GITHUB}" ;;
    esac
}

sha256() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | cut -d' ' -f1
    elif command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$1" | cut -d' ' -f1
    else
        die "need sha256sum or shasum to verify the download"
    fi
}

main() {
    need uname
    need tar
    platform=$(detect_platform)

    if [ -n "${URUBU_VERSION:-}" ]; then
        tag="v${URUBU_VERSION#v}"
    else
        tag=$(latest_tag)
    fi
    version=${tag#v}

    ext=tar.gz
    exe=urubu
    if [ "${platform%%-*}" = windows ]; then
        ext=zip
        exe=urubu.exe
        need unzip
    fi
    name="urubu-${version}-${platform}"
    archive="${name}.${ext}"
    base="${GITHUB}/releases/download/${tag}"
    dest="${URUBU_INSTALL_DIR:-$HOME/.local/bin}"

    tmp=$(mktemp -d 2>/dev/null || mktemp -d -t urubu)
    trap 'rm -rf "$tmp"' EXIT INT TERM

    say "installing urubu ${version} (${platform})"
    fetch "${base}/${archive}" "${tmp}/${archive}" || die "download failed: ${base}/${archive}"
    fetch "${base}/SHA256SUMS.txt" "${tmp}/SHA256SUMS.txt" || die "download failed: SHA256SUMS.txt"

    expected=$(awk -v f="$archive" '{ n = $2; sub(/^\*/, "", n) } n == f { print $1 }' "${tmp}/SHA256SUMS.txt")
    [ -n "$expected" ] || die "no checksum listed for ${archive}"
    actual=$(sha256 "${tmp}/${archive}")
    [ "$expected" = "$actual" ] || die "checksum mismatch for ${archive}"

    if [ "$ext" = zip ]; then
        unzip -q "${tmp}/${archive}" -d "$tmp"
    else
        tar -xzf "${tmp}/${archive}" -C "$tmp"
    fi
    [ -f "${tmp}/${name}/${exe}" ] || die "archive does not contain ${name}/${exe}"

    if [ -n "${URUBU_SKILLS_DIR:-}" ]; then
        skill_src="$tmp/$name/.agents/skills/urubu/SKILL.md"
        skill_dir="$URUBU_SKILLS_DIR/urubu"
        [ -s "$skill_src" ] || die "release $tag does not include the Urubu skill"
        [ ! -L "$skill_dir" ] || die "refusing to replace a linked skill: $skill_dir"
        [ ! -d "$skill_dir/SKILL.md" ] || die "expected a file at $skill_dir/SKILL.md"
        mkdir -p "$skill_dir"
        skill_tmp=$(mktemp "$skill_dir/.SKILL.md.XXXXXX")
        cp "$skill_src" "$skill_tmp"
        mv -f "$skill_tmp" "$skill_dir/SKILL.md"
        say "installed $skill_dir/SKILL.md"
    fi

    mkdir -p "$dest"
    # Copy then rename so a running urubu is replaced atomically.
    cp "${tmp}/${name}/${exe}" "${dest}/.${exe}.new"
    chmod 755 "${dest}/.${exe}.new"
    mv -f "${dest}/.${exe}.new" "${dest}/${exe}"
    say "installed ${dest}/${exe}"

    case ":${PATH}:" in
        *":${dest}:"*) ;;
        *) say "note: ${dest} is not on PATH; add: export PATH=\"${dest}:\$PATH\"" ;;
    esac
    command -v blood >/dev/null 2>&1 || say "note: urubu needs the Blood toolchain (blood) on PATH"
    if [ -n "${URUBU_SKILLS_DIR:-}" ]; then
        say "open a Blood project in your agent and ask: Use Urubu"
    fi
}

main "$@"
