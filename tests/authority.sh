#!/usr/bin/env bash
# Disposable integration checks for H018 manifest authority history.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/urubu-authority.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
ws="$tmp/authority workspace"
blood build -o "$tmp/urubu"

expect() {
    local want=$1 status=0
    shift
    "$tmp/urubu" "$@" --format json >"$tmp/out" 2>"$tmp/err" || status=$?
    if [[ $status != "$want" ]] ||
       [[ $want == 2 && ( -s "$tmp/out" || ! -s "$tmp/err" ) ]]; then
        printf 'Expected exit %s, got %s: urubu %s\n' "$want" "$status" "$*" >&2
        cat "$tmp/out" "$tmp/err" >&2
        exit 1
    fi
}

findings() {
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert.equal(doc.schema_version, 1);
        assert.deepEqual(doc.findings.map(f => f.rule), process.argv.slice(1));
        for (const f of doc.findings) {
            if (f.rule === "H018") {
                assert.deepEqual([f.path, f.symbol, f.actual, f.limit, f.severity],
                    ["app/package.blood", "lib", 1, 0, "warning"]);
                assert.match(f.message, /caps: \.Env/);
            }
        }
    ' "$@" <"$tmp/out"
}

snapshot() {
    git -C "$1" -c user.name=Fixture -c user.email=fixture@example.invalid \
        commit-tree "$(git -C "$1" write-tree)" -m fixture
}

mkdir -p "$ws/app" "$ws/lib"
printf 'Workspace { members: ["app", "lib"] }\n' >"$ws/workspace.blood"
printf 'Package { name: "lib", src: ".", caps: [.Fs] }\n' >"$ws/lib/package.blood"
printf 'namespace lib\npub fn value() -> i64 { 1 }\n' >"$ws/lib/lib.blood"
printf 'Package { name: "app", src: ".", entry: "app.main", caps: [.Fs, .Env], deps: [Dep { name: "lib", caps: [.Fs] }] }\n' >"$ws/app/package.blood"
printf 'namespace app\npub fn main() -> i64 { lib.value() }\n' >"$ws/app/main.blood"
git init -q "$ws"
git -C "$ws" add .
before=$(snapshot "$ws")

printf 'Package { name: "app", src: ".", entry: "app.main", caps: [.Fs, .Env], deps: [Dep { name: "lib", caps: [.Fs, .Env] }] }\n' >"$ws/app/package.blood"
git -C "$ws" add .
expect 1 diff "$before" "$ws" --select H018 --fail-on info
findings H018
expect 1 review "$ws" --base "$before" --select H018 --fail-on info
findings H018

printf 'Package { name: "app", src: ".", entry: "app.main", caps: [.Fs, .Env], deps: [Dep { name: "lib", caps: [.Fs] }] }\n' >"$ws/app/package.blood"
git -C "$ws" add .
expect 0 diff "$before" "$ws" --select H018 --fail-on info
findings

echo "Authority history checks passed"
