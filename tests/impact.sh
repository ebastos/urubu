#!/usr/bin/env bash
# Disposable integration checks for `urubu impact`. Never runs target tests.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/urubu-impact.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
app="$tmp/project with spaces"
mkdir -p "$app/util"
blood build -o "$tmp/urubu"

cat >"$app/package.blood" <<'EOF'
Package {
    name: "demo"
    src: "."
    entry: "demo.main"
}
EOF
cat >"$app/main.blood" <<'EOF'
namespace demo

pub fn main() -> i64 {
    helper(1)
}

fn helper(x: i64) -> i64 {
    inner(x) + 1
}

fn inner(x: i64) -> i64 {
    x * 2
}

priv fn secret(move v: Vec<u8>) -> u64 fails { std.Malformed } {
    std.text.from_utf8(move v)?.len()
}
EOF
cat >"$app/util/extra.blood" <<'EOF'
namespace util.extra

pub fn call_helper(x: i64) -> i64 {
    demo.helper(x)
}

pub fn helper(x: i64) -> i64 {
    x
}
EOF
cat >"$app/demo_tests.blood" <<'EOF'
namespace demo

fn test_helper(x: i64) -> i64 {
    helper(x) + 10
}

test "helper direct" {
    assert helper(1) == 3
}

test "helper via test helper" {
    assert test_helper(1) == 13
}

// If impact ran target tests, this assertion would fail and callers would
// never reach the impact report.
test "must not run" {
    assert helper(1) == 0
}

test "secret direct" {
    let bytes: Vec<u8> = [65]
    let _ = try secret(move bytes)
}
EOF

expect() {
    local want=$1 status=0
    shift
    "$tmp/urubu" "$@" >"$tmp/out" 2>"$tmp/err" || status=$?
    if [[ $status != "$want" ]] ||
       [[ $want == 2 && ( -s "$tmp/out" || ! -s "$tmp/err" ) ]]; then
        printf 'Expected exit %s, got %s: urubu %s\n' "$want" "$status" "$*" >&2
        cat "$tmp/out" "$tmp/err" >&2
        exit 1
    fi
}

expect 0 impact demo.helper "$app" --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.schema_version, 1);
    assert.equal(doc.command, "impact");
    assert.equal(doc.target.name, "demo.helper");
    assert.equal(doc.target.signature, "fn helper(x: i64) -> i64");
    assert.equal(doc.count, 6);
    assert.equal(doc.callers.length, doc.count);
    assert.deepEqual(doc.scope.modules, [".", "util"]);
    assert.deepEqual(doc.scope.entry_points, ["demo.main"]);
    assert.deepEqual([doc.scope.production_callers, doc.scope.test_callers], [2, 4]);
    assert.deepEqual([doc.scope.max_depth, doc.scope.truncated, doc.scope.complete], [2, false, true]);
    assert.equal(doc.scope.tests_executed, false);
    const main = doc.callers.find(c => c.name === "demo.main");
    assert(main.entry_point && !main.test_only);
    assert(main.signature.includes("pub fn main()"));
    const helper = doc.callers.find(c => c.name === "demo.test_helper");
    assert(helper.test_only && helper.file === "demo_tests.blood");
    const test = doc.callers.find(c => c.name === "demo.helper via test helper");
    assert(test.test_only && test.depth === 2);
' <"$tmp/out"

expect 0 impact demo.helper "$app" --format json --limit 1
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.count, 1);
    assert.equal(doc.scope.limit, 1);
    assert.equal(doc.scope.truncated, true);
    assert.equal(doc.scope.complete, false);
' <"$tmp/out"

expect 0 impact demo.secret "$app" --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert(doc.target.signature.includes("move v: Vec<u8>"));
    assert(doc.target.signature.includes("fails { std.Malformed }"));
' <"$tmp/out"

expect 0 impact demo.helper "$app" --limit 2
grep -q 'Truncated: caller limit reached' "$tmp/out"
grep -q 'tests executed: no' "$tmp/out"
expect 2 impact demo.nope "$app" --format json
grep -q 'cannot resolve impact symbol' "$tmp/err"
expect 2 impact helper "$app" --format json
grep -q 'ambiguous impact symbol' "$tmp/err"
expect 2 impact demo.helper "$app" --limit 1001
expect 2 check "$app" --limit 1

# Output uses exclusive creation and leaves existing files untouched.
expect 0 impact demo.helper "$app" --format json -o "$tmp/impact report.json"
test -s "$tmp/impact report.json"
cp "$tmp/impact report.json" "$tmp/original.json"
expect 2 impact demo.helper "$app" --format json -o "$tmp/impact report.json"
cmp "$tmp/impact report.json" "$tmp/original.json"

# Compiler failure and malformed or incomplete caller reports are errors,
# never successful empty impact reports.
cat >"$app/broken.blood" <<'EOF'
namespace demo
fn broken( {
EOF
cp "$app/broken.blood" "$tmp/broken.original"
expect 2 impact demo.helper "$app" --format json --fail-on never
cmp "$tmp/broken.original" "$app/broken.blood"
rm "$app/broken.blood"

mkdir "$tmp/fakebin"
cat >"$tmp/fakebin/blood" <<'EOF'
#!/bin/sh
case "$2" in
    map)
        case " $* " in
            *" --kind test "*) printf '%s\n' '[]' ;;
            *) printf '%s\n' '{"outline":[{"name":"demo.helper","file":"main.blood","module":".","kind":"fn","sig":"fn helper()","cc":1,"exprs":1,"callers":0,"callees":0,"wrapper":false}],"skipped":0}' ;;
        esac
        ;;
    show) printf '%s\n' '{"target":"demo.helper","mode":"direct","edges":"calls","count":1,"callers":[]}' ;;
esac
EOF
chmod +x "$tmp/fakebin/blood"
PATH="$tmp/fakebin:$PATH" expect 2 impact demo.helper "$app" --format json
grep -q 'inconsistent blood show --callers result' "$tmp/err"

cat >"$tmp/fakebin/blood" <<'EOF'
#!/bin/sh
printf '%s\n' '{not json'
EOF
chmod +x "$tmp/fakebin/blood"
PATH="$tmp/fakebin:$PATH" expect 2 impact demo.helper "$app" --format json
grep -q 'unexpected compiler JSON' "$tmp/err"

# Expansion stops as soon as the caller limit is reached; no extra show query.
mkdir -p "$tmp/fakebin"
cat >"$tmp/fakebin/blood" <<'EOF'
#!/bin/sh
printf '%s\n' "$2" >>"$IMPACT_LOG"
case "$2" in
    map)
        case " $* " in
            *" --kind test "*) printf '%s\n' '[]' ;;
            *) printf '%s\n' '{"outline":[{"name":"demo.target","file":"main.blood","module":".","kind":"fn","sig":"fn target()","cc":1,"exprs":1,"callers":0,"callees":0,"wrapper":false},{"name":"demo.a","file":"a.blood","module":".","kind":"fn","sig":"fn a()","cc":1,"exprs":1,"callers":0,"callees":0,"wrapper":false},{"name":"demo.b","file":"b.blood","module":".","kind":"fn","sig":"fn b()","cc":1,"exprs":1,"callers":0,"callees":0,"wrapper":false},{"name":"demo.c","file":"c.blood","module":".","kind":"fn","sig":"fn c()","cc":1,"exprs":1,"callers":0,"callees":0,"wrapper":false}],"skipped":0}' ;;
        esac
        ;;
    show)
        printf '%s\n' '{"target":"demo.target","mode":"direct","edges":"calls","count":3,"callers":[{"name":"demo.a","file":"a.blood","kind":"fn","depth":1},{"name":"demo.b","file":"b.blood","kind":"fn","depth":1},{"name":"demo.c","file":"c.blood","kind":"fn","depth":1}]}'
        ;;
esac
EOF
chmod +x "$tmp/fakebin/blood"
: >"$tmp/impact-calls"
PATH="$tmp/fakebin:$PATH" IMPACT_LOG="$tmp/impact-calls" expect 0 impact demo.target "$app" --format json --limit 2
[[ $(grep -c '^show$' "$tmp/impact-calls") == 1 ]]
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.scope.truncated, true);
    assert.equal(doc.scope.complete, false);
    assert.equal(doc.count, 2);
' <"$tmp/out"

echo "Urubu impact integration checks passed"