#!/usr/bin/env bash
# Exercise the release installer offline with the archive from package.sh.
set -euo pipefail
bundle=$1
export URUBU_VERSION=$2
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export HOME="$scratch" URUBU_INSTALL_DIR="$scratch/bin"

# The installer sets its own EXIT trap, so source it only in a subshell.
curl() {
    while [[ $# -gt 0 && $1 != -o ]]; do shift; done
    case "$3" in
        */SHA256SUMS.txt) cp "$bundle.sha256" "$2" ;;
        */"${bundle##*/}") cp "$bundle" "$2" ;;
        *) return 1 ;;
    esac
}

unset URUBU_SKILLS_DIR
( source site/install.sh )
[[ -x "$scratch/bin/urubu" && ! -e "$HOME/.agents" ]]

export URUBU_SKILLS_DIR="$scratch/agent skills"
installed="$URUBU_SKILLS_DIR/urubu/SKILL.md"
( source site/install.sh )
cmp .agents/skills/urubu/SKILL.md "$installed"
[[ ! -e "$URUBU_SKILLS_DIR/urubu-release" ]]

# An upgrade must replace the skill, not follow a file symlink.
mv "$installed" "$scratch/original"
ln -s "$scratch/original" "$installed"
( source site/install.sh )
[[ ! -L "$installed" ]]
cmp .agents/skills/urubu/SKILL.md "$installed"
