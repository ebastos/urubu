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

pub struct Config {
    value: i64,
}

fn make_default_value() -> i64 {
    let cfg = Config { value: 1 }
    read_config(cfg)
}

fn read_config(cfg: Config) -> i64 {
    cfg.value
}

pub fn main() -> i64 {
    helper(make_default_value())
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

test "config direct" {
    let cfg = Config { value: 2 }
    assert read_config(cfg) == 2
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
    assert.equal(doc.scope.edges, "calls");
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
expect 2 impact demo.Config "$app" --kind bogus
grep -q 'invalid --kind: bogus' "$tmp/err"
expect 2 check "$app" --kind all
grep -q -- '--kind applies only to impact' "$tmp/err"
expect 2 review "$app" --kind all
grep -q -- '--kind applies only to impact' "$tmp/err"
expect 2 similar demo.helper "$app" --kind all
grep -q -- '--kind applies only to impact' "$tmp/err"
expect 2 check "$app" --limit 1

expect 0 impact demo.Config "$app" --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.target.name, "demo.Config");
    assert.equal(doc.target.kind, "struct");
    assert.equal(doc.scope.edges, "all");
    assert.deepEqual(doc.scope.entry_points, ["demo.main"]);
    const makeVal = doc.callers.find(c => c.name === "demo.make_default_value");
    assert(makeVal && makeVal.depth === 1 && !makeVal.test_only);
    const readCfg = doc.callers.find(c => c.name === "demo.read_config");
    assert(readCfg && readCfg.depth === 1 && !readCfg.test_only);
    const main = doc.callers.find(c => c.name === "demo.main");
    assert(main && main.depth === 2 && main.entry_point && !main.test_only);
    const cfgTest = doc.callers.find(c => c.name === "demo.config direct");
    assert(cfgTest && cfgTest.depth === 1 && cfgTest.test_only);
' <"$tmp/out"

expect 0 impact demo.Config "$app" --kind types --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.scope.edges, "types");
    assert(doc.callers.some(c => c.name === "demo.main" && c.depth === 2));
' <"$tmp/out"

# Workspace packages may give the same qualified name to private functions.
# Expansion must keep their file identity instead of querying an ambiguous name.
ws="$tmp/workspace"
mkdir -p "$ws/app" "$ws/lib"
cat >"$ws/workspace.blood" <<'EOF'
Workspace { members: ["app", "lib"] }
EOF
cat >"$ws/app/package.blood" <<'EOF'
Package {
    name: "app"
    src: "."
    entry: "shared.main"
}
EOF
cat >"$ws/lib/package.blood" <<'EOF'
Package {
    name: "lib"
    src: "."
    deps: [Dep { name: "app" }]
}
EOF
cat >"$ws/app/main.blood" <<'EOF'
namespace shared

pub fn main() -> i64 {
    private_caller(1)
}

pub fn target(x: i64) -> i64 {
    x
}

priv fn private_caller(x: i64) -> i64 {
    target(x)
}
EOF
cat >"$ws/lib/lib.blood" <<'EOF'
namespace shared

pub fn call_target(x: i64) -> i64 {
    private_caller(x)
}

priv fn private_caller(x: i64) -> i64 {
    target(x)
}
EOF
cat >"$ws/app/app_tests.blood" <<'EOF'
namespace shared

priv fn test_private(x: i64) -> i64 {
    target(x)
}

fn run_a(x: i64) -> i64 {
    test_private(x)
}

test "app private caller" {
    assert run_a(1) == 1
}
EOF
cat >"$ws/lib/lib_tests.blood" <<'EOF'
namespace shared

priv fn test_private(x: i64) -> i64 {
    target(x)
}

fn run_b(x: i64) -> i64 {
    test_private(x)
}

test "lib private caller" {
    assert run_b(1) == 1
}
EOF
expect 0 impact shared.target "$ws" --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.target.file, "app/main.blood");
    assert.equal(doc.count, 10);
    const production = doc.callers.filter(c => c.name === "shared.private_caller");
    assert.deepEqual(production.map(c => c.file).sort(), ["app/main.blood", "lib/lib.blood"]);
    assert(production.every(c => c.depth === 1 && !c.test_only));
    const tests = doc.callers.filter(c => c.name === "shared.test_private");
    assert.deepEqual(tests.map(c => c.file).sort(), ["app/app_tests.blood", "lib/lib_tests.blood"]);
    assert(tests.every(c => c.depth === 1 && c.test_only));
    assert.deepEqual([doc.scope.production_callers, doc.scope.test_callers], [4, 6]);
    assert.deepEqual(doc.scope.modules, ["app", "lib"]);
    assert.deepEqual(doc.scope.entry_points, ["shared.main"]);
' <"$tmp/out"

# Log real compiler argv without changing it: each private expansion must be
# file-qualified, including same-name private helpers in test files.
real_blood=$(command -v blood)
mkdir -p "$tmp/wrapbin"
cat >"$tmp/wrapbin/blood" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$IMPACT_LOG"
exec "$REAL_BLOOD" "$@"
EOF
chmod +x "$tmp/wrapbin/blood"
: >"$tmp/private-calls"
PATH="$tmp/wrapbin:$PATH" REAL_BLOOD="$real_blood" IMPACT_LOG="$tmp/private-calls" \
    expect 0 impact shared.target "$ws" --format json
for operand in \
    app/app_tests.blood:shared.test_private \
    app/main.blood:shared.private_caller \
    lib/lib.blood:shared.private_caller \
    lib/lib_tests.blood:shared.test_private
do
    if ! grep -F -- "$operand" "$tmp/private-calls" >/dev/null; then
        printf 'Missing file-qualified private operand: %s\n' "$operand" >&2
        cat "$tmp/private-calls" >&2
        exit 1
    fi
done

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
all=false
case " $* " in *" --all "*) all=true ;; esac
case "$2" in
    map)
        case " $* " in
            *" --kind test "*)
                if [ "$all" = true ]; then
                    printf '%s\n' '[{"name":"demo.helper test","file":"main.blood"}]'
                else
                    printf '%s\n' '{"truncated":true,"groups":[]}'
                fi
                ;;
            *" --file "*)
                if [ "$all" = true ]; then
                    printf '%s\n' '[]'
                else
                    printf '%s\n' '{"truncated":true,"groups":[]}'
                fi
                ;;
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
all=false
case " $* " in *" --all "*) all=true ;; esac
case "$2" in
    map)
        case " $* " in
            *" --kind test "*)
                if [ "$all" = true ]; then
                    printf '%s\n' '[{"name":"demo.fake test","file":"fake_tests.blood"}]'
                else
                    printf '%s\n' '{"truncated":true,"groups":[]}'
                fi
                ;;
            *" --file "*)
                if [ "$all" = true ]; then
                    printf '%s\n' '[]'
                else
                    printf '%s\n' '{"truncated":true,"groups":[]}'
                fi
                ;;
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

# Non-function target kinds: nested type chains, traits/impls, recursion, const,
# test-file private structs, and same-name private production structs.
kinds="$tmp/kinds"
mkdir -p "$kinds"
cat >"$kinds/package.blood" <<'EOF'
Package {
    name: "kinddemo"
    src: "."
    entry: "kinddemo.main"
}
EOF
cat >"$kinds/main.blood" <<'EOF'
namespace kinddemo

pub struct Inner {
    n: i64,
}

pub enum Token {
    Num { v: Inner },
}

fn show(t: Token) -> i64 {
    match t {
        .Num { v } => v.n,
    }
}

fn make_token() -> Token {
    .Num { v: Inner { n: use_magic() } }
}

fn run_token() -> i64 {
    show(make_token())
}

pub trait Greeter {
    fn greet(b: Self) -> i64
}

pub struct Bot {
    id: i64,
}

impl Greeter for Bot {
    fn greet(b: Bot) -> i64 {
        b.id
    }
}

fn use_bot(b: Bot) -> i64 {
    b.greet()
}

pub struct Node {
    next: Option<Box<Node>>,
}

fn touch_node(n: Node) -> bool {
    match n.next {
        .Some(_) => true,
        .None => false,
    }
}

pub const MAGIC: i64 = 7

fn use_magic() -> i64 {
    MAGIC
}

pub fn main() -> i64 {
    run_token() + use_bot(Bot { id: 1 })
}
EOF
cat >"$kinds/a.blood" <<'EOF'
namespace kinddemo

priv struct LocalPriv {
    x: i64,
}

pub fn use_local() -> i64 {
    let s = LocalPriv { x: 1 }
    s.x
}
EOF
cat >"$kinds/kinddemo_tests.blood" <<'EOF'
namespace kinddemo

priv struct TestOnly {
    flag: i64,
}

fn make_test_only() -> TestOnly {
    TestOnly { flag: 1 }
}

test "test only struct" {
    assert make_test_only().flag == 1
}
EOF

# Nested type chain: Inner -> Token (depth 1) -> show (depth 2) -> main (depth 3)
expect 0 impact kinddemo.Inner "$kinds" --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.target.kind, "struct");
    assert.equal(doc.scope.edges, "all");
    const token = doc.callers.find(c => c.name === "kinddemo.Token");
    assert(token && token.kind === "enum" && token.depth === 1);
    const show = doc.callers.find(c => c.name === "kinddemo.show");
    assert(show && show.kind === "fn" && show.depth === 2);
    const main = doc.callers.find(c => c.name === "kinddemo.main");
    assert(main && main.entry_point && main.depth === 3);
    assert(doc.scope.entry_points.includes("kinddemo.main"));
' <"$tmp/out"

# Trait: default edges=all, explicit --kind traits, and explicit --kind impls
expect 0 impact kinddemo.Greeter "$kinds" --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.target.kind, "trait");
    assert.equal(doc.scope.edges, "all");
    assert(doc.callers.some(c => c.kind === "impl" && c.depth === 1));
' <"$tmp/out"

expect 0 impact kinddemo.Greeter "$kinds" --kind traits --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.scope.edges, "traits");
' <"$tmp/out"

expect 0 impact kinddemo.Greeter "$kinds" --kind impls --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.scope.edges, "impls");
    assert(doc.callers.some(c => c.kind === "impl" && c.depth === 1));
' <"$tmp/out"

# Recursive struct terminates cleanly
expect 0 impact kinddemo.Node "$kinds" --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.scope.edges, "all");
    assert(doc.callers.some(c => c.name === "kinddemo.touch_node" && c.depth === 1));
' <"$tmp/out"

# Const target defaults to all and finds referencing fn + main
expect 0 impact kinddemo.MAGIC "$kinds" --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.target.kind, "const");
    assert.equal(doc.scope.edges, "all");
    assert(doc.callers.some(c => c.name === "kinddemo.use_magic" && c.depth === 1));
    assert(doc.callers.some(c => c.name === "kinddemo.main" && c.depth === 4 && c.entry_point));
' <"$tmp/out"

# Test-file private struct defaults to all, uses file-qualified operand, finds helper + test
: >"$tmp/testonly-calls"
PATH="$tmp/wrapbin:$PATH" REAL_BLOOD="$real_blood" IMPACT_LOG="$tmp/testonly-calls" \
    expect 0 impact kinddemo.TestOnly "$kinds" --format json
grep -F -- "kinddemo_tests.blood:kinddemo.TestOnly" "$tmp/testonly-calls" >/dev/null
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.target.kind, "struct");
    assert.equal(doc.target.file, "kinddemo_tests.blood");
    assert.equal(doc.scope.edges, "all");
    assert(doc.callers.some(c => c.name === "kinddemo.make_test_only" && c.depth === 1 && c.test_only));
    assert(doc.callers.some(c => c.name === "kinddemo.test only struct" && c.depth === 2 && c.test_only));
' <"$tmp/out"

# Private production struct uses file-qualified operand and defaults to all
: >"$tmp/localpriv-calls"
PATH="$tmp/wrapbin:$PATH" REAL_BLOOD="$real_blood" IMPACT_LOG="$tmp/localpriv-calls" \
    expect 0 impact kinddemo.LocalPriv "$kinds" --format json
grep -F -- "a.blood:kinddemo.LocalPriv" "$tmp/localpriv-calls" >/dev/null
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.target.kind, "struct");
    assert.equal(doc.target.file, "a.blood");
    assert.equal(doc.scope.edges, "all");
    assert(doc.callers.some(c => c.name === "kinddemo.use_local" && c.depth === 1));
' <"$tmp/out"

# Same-name private production structs across workspace packages are ambiguous unqualified
privws="$tmp/privws"
mkdir -p "$privws/app" "$privws/lib"
cat >"$privws/workspace.blood" <<'EOF'
Workspace { members: ["app", "lib"] }
EOF
cat >"$privws/app/package.blood" <<'EOF'
Package {
    name: "app"
    src: "."
    entry: "shared.main"
}
EOF
cat >"$privws/lib/package.blood" <<'EOF'
Package {
    name: "lib"
    src: "."
    deps: [Dep { name: "app" }]
}
EOF
cat >"$privws/app/main.blood" <<'EOF'
namespace shared

priv struct SamePriv {
    x: i64,
}

pub fn main() -> i64 {
    let s = SamePriv { x: 1 }
    s.x
}
EOF
cat >"$privws/lib/lib.blood" <<'EOF'
namespace shared

priv struct SamePriv {
    y: i64,
}

pub fn use_b() -> i64 {
    let s = SamePriv { y: 2 }
    s.y
}
EOF
expect 2 impact shared.SamePriv "$privws" --format json
grep -q 'ambiguous impact symbol' "$tmp/err"

# Change-scoped impact: only changed definitions (plus all definitions in new/untracked files)
chg="$tmp/changed"
mkdir -p "$chg"
cat >"$chg/package.blood" <<'EOF'
Package {
    name: "chgdemo"
    src: "."
    entry: "chgdemo.main"
}
EOF
cat >"$chg/main.blood" <<'EOF'
namespace chgdemo

pub fn main() -> i64 {
    used_a(1)
}

pub fn other_caller() -> i64 {
    used_b(2)
}
EOF
cat >"$chg/helpers.blood" <<'EOF'
namespace chgdemo

pub struct Config {
    value: i64,
}

pub fn read_config(cfg: Config) -> i64 {
    cfg.value
}

pub fn used_a(x: i64) -> i64 {
    x + 1
}

pub fn used_b(x: i64) -> i64 {
    x + 2
}
EOF
cat >"$chg/chgdemo_tests.blood" <<'EOF'
namespace chgdemo

test "calls used_a" {
    assert used_a(1) == 2
}

test "calls used_b" {
    assert used_b(1) == 3
}
EOF
git -C "$chg" init -q
git -C "$chg" config user.email "test@example.com"
git -C "$chg" config user.name "Test"
git -C "$chg" add .
git -C "$chg" commit -q -m init

# Clean working tree: zero changed targets, valid report
expect 0 impact --changed-since HEAD "$chg" --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.schema_version, 1);
    assert.equal(doc.command, "impact");
    assert.equal(doc.revision, "HEAD");
    assert.equal(doc.target_count, 0);
    assert.deepEqual(doc.targets, []);
    assert.equal(doc.count, 0);
    assert.deepEqual(doc.callers, []);
    assert.equal(doc.scope.edges, "calls");
    assert.equal(doc.scope.complete, true);
    assert.equal(doc.scope.tests_executed, false);
' <"$tmp/out"

# Modify ONLY used_a (leave used_b untouched) + comment-only edit inside used_b
cat >"$chg/helpers.blood" <<'EOF'
namespace chgdemo

pub struct Config {
    value: i64,
}

pub fn read_config(cfg: Config) -> i64 {
    cfg.value
}

pub fn used_a(x: i64) -> i64 {
    x + 10
}

pub fn used_b(x: i64) -> i64 {
    // comment-only edit must not mark used_b changed
    x + 2
}
EOF
expect 0 impact --changed-since HEAD "$chg" --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.target_count, 1);
    assert.deepEqual(doc.targets.map(t => t.name), ["chgdemo.used_a"]);
    assert.equal(doc.scope.edges, "calls");
    assert.equal(doc.scope.complete, true);
    assert.equal(doc.scope.tests_executed, false);
    const names = doc.callers.map(c => c.name);
    assert(names.includes("chgdemo.main"));
    assert(names.includes("chgdemo.calls used_a"));
    assert(!names.includes("chgdemo.other_caller"));
    assert(!names.includes("chgdemo.calls used_b"));
    assert(doc.scope.entry_points.includes("chgdemo.main"));
    assert.equal(doc.scope.production_callers, 1);
    assert.equal(doc.scope.test_callers, 1);
' <"$tmp/out"

# Human output for changed-since
expect 0 impact --changed-since HEAD "$chg"
grep -q 'Impact (--changed-since HEAD): 1 changed target(s)' "$tmp/out"
grep -q 'Targets:' "$tmp/out"
grep -q 'chgdemo.used_a' "$tmp/out"
grep -q 'Callers:' "$tmp/out"

# Modify struct Config + used_a simultaneously -> mixed edges
cat >"$chg/helpers.blood" <<'EOF'
namespace chgdemo

pub struct Config {
    value: i64,
    extra: i64,
}

pub fn read_config(cfg: Config) -> i64 {
    cfg.value
}

pub fn used_a(x: i64) -> i64 {
    x + 10
}

pub fn used_b(x: i64) -> i64 {
    // comment-only edit must not mark used_b changed
    x + 2
}
EOF
expect 0 impact --changed-since HEAD "$chg" --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.target_count, 2);
    assert.deepEqual(doc.targets.map(t => t.name), ["chgdemo.Config", "chgdemo.used_a"]);
    assert.equal(doc.scope.edges, "mixed");
    const names = doc.callers.map(c => c.name);
    assert(names.includes("chgdemo.read_config"));
    assert(names.includes("chgdemo.main"));
    assert(names.includes("chgdemo.calls used_a"));
    assert(!names.includes("chgdemo.other_caller"));
' <"$tmp/out"

# Add untracked nonignored .blood file -> its definitions appear in targets
cat >"$chg/extra.blood" <<'EOF'
namespace chgdemo

pub fn brand_new() -> i64 {
    42
}
EOF
expect 0 impact --changed-since HEAD "$chg" --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.deepEqual(doc.targets.map(t => t.name), ["chgdemo.Config", "chgdemo.brand_new", "chgdemo.used_a"]);
' <"$tmp/out"

# Invalid revision and conflicting symbol + path with --changed-since fail closed (exit 2, empty stdout)
expect 2 impact --changed-since HEAD~999 "$chg" --format json
expect 2 impact used_a sub --changed-since HEAD
expect 2 impact used_a "$chg" --changed-since HEAD --format json

# Bare relative directory name matches `similar --changed-since` parity
(
    cd "$tmp"
    expect 0 impact --changed-since HEAD changed --format json
)
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.deepEqual(doc.targets.map(t => t.name), ["chgdemo.Config", "chgdemo.brand_new", "chgdemo.used_a"]);
' <"$tmp/out"

# Test impl method body edit, deleted declaration, namespace change, and symlink refusal
rm -f "$chg/extra.blood"
git -C "$chg" checkout -q -- helpers.blood
cat >"$chg/impldemo.blood" <<'EOF'
namespace chgdemo

pub trait Scorer {
    fn score(c: Self) -> i64
}

impl Scorer for Config {
    fn score(c: Config) -> i64 {
        c.value
    }
}

pub fn call_score(cfg: Config) -> i64 {
    cfg.score()
}

pub fn obsolete(x: i64) -> i64 {
    x + 99
}
EOF
git -C "$chg" add impldemo.blood
git -C "$chg" commit -q -m add-impl

# Edit ONLY impl method body
cat >"$chg/impldemo.blood" <<'EOF'
namespace chgdemo

pub trait Scorer {
    fn score(c: Self) -> i64
}

impl Scorer for Config {
    fn score(c: Config) -> i64 {
        c.value + 5
    }
}

pub fn call_score(cfg: Config) -> i64 {
    cfg.score()
}

pub fn obsolete(x: i64) -> i64 {
    x + 99
}
EOF
expect 0 impact --changed-since HEAD "$chg" --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.deepEqual(doc.targets.map(t => t.name), ["chgdemo.Scorer_for_Config"]);
    assert.equal(doc.scope.complete, true);
    assert.equal(doc.removed, undefined);
' <"$tmp/out"

# Delete a function inside a modified file -> removed lists it and scope.complete == false
cat >"$chg/impldemo.blood" <<'EOF'
namespace chgdemo

pub trait Scorer {
    fn score(c: Self) -> i64
}

impl Scorer for Config {
    fn score(c: Config) -> i64 {
        c.value
    }
}

pub fn call_score(cfg: Config) -> i64 {
    cfg.score()
}
EOF
expect 0 impact --changed-since HEAD "$chg" --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.deepEqual(doc.removed, ["impldemo.blood:obsolete"]);
    assert.equal(doc.scope.complete, false);
' <"$tmp/out"
expect 0 impact --changed-since HEAD "$chg"
grep -q 'Omitted removals (not in current graph): impldemo.blood:obsolete' "$tmp/out"

# Changing namespace marks declarations in that file changed
cat >"$chg/nsfile.blood" <<'EOF'
namespace alpha_ns

pub fn ns_fn(x: i64) -> i64 {
    x
}
EOF
git -C "$chg" add nsfile.blood
git -C "$chg" commit -q -m add-nsfile
cat >"$chg/nsfile.blood" <<'EOF'
namespace beta_ns

pub fn ns_fn(x: i64) -> i64 {
    x
}
EOF
git -C "$chg" checkout -q -- impldemo.blood
expect 0 impact --changed-since HEAD "$chg" --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.deepEqual(doc.targets.map(t => t.name), ["beta_ns.ns_fn"]);
' <"$tmp/out"
git -C "$chg" checkout -q -- nsfile.blood

# Replacing a tracked .blood file with a symlink fails closed (exit 2, empty stdout)
ln -sf "$chg/helpers.blood" "$chg/nsfile.blood"
expect 2 impact --changed-since HEAD "$chg" --format json
grep -q 'unsupported working-tree entry' "$tmp/err"
git -C "$chg" checkout -q -- nsfile.blood

# Companion method edit selects ONLY Config.bump (not struct Config or Config.keep)
cat >"$chg/methods.blood" <<'EOF'
namespace chgdemo

pub fn Config.bump(c: Config) -> i64 {
    c.value + 1
}

pub fn Config.keep(c: Config) -> i64 {
    c.value + 2
}

pub fn call_bump(c: Config) -> i64 {
    c.bump()
}

pub fn call_keep(c: Config) -> i64 {
    c.keep()
}
EOF
cat >"$chg/main.blood" <<'EOF'
namespace chgdemo

pub service Greet {
    fn hello() -> i64
}

pub layer Greet.Plain: Greet {
    fn hello() -> i64 { 1 }
}

pub fn main() -> i64 {
    let cfg = Config { value: 1 }
    let g = provide { Greet.Plain } { Greet.hello() }
    used_a(1) + call_bump(cfg) + g
}

pub fn other_caller() -> i64 {
    used_b(2)
}
EOF
git -C "$chg" add methods.blood main.blood
git -C "$chg" commit -q -m add-methods-and-layer

cat >"$chg/methods.blood" <<'EOF'
namespace chgdemo

pub fn Config.bump(c: Config) -> i64 {
    c.value + 10
}

pub fn Config.keep(c: Config) -> i64 {
    c.value + 2
}

pub fn call_bump(c: Config) -> i64 {
    c.bump()
}

pub fn call_keep(c: Config) -> i64 {
    c.keep()
}
EOF
expect 0 impact --changed-since HEAD "$chg" --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.deepEqual(doc.targets.map(t => t.name), ["chgdemo.Config.bump"]);
    const names = doc.callers.map(c => c.name);
    assert(names.includes("chgdemo.call_bump"));
    assert(names.includes("chgdemo.main"));
    assert(!names.includes("chgdemo.call_keep"));
    assert(!names.includes("chgdemo.Config.keep"));
    assert(!names.includes("chgdemo.Config"));
' <"$tmp/out"
git -C "$chg" checkout -q -- methods.blood

# Editing dotted layer Greet.Plain selects ONLY chgdemo.Greet.Plain (not service Greet)
cat >"$chg/main.blood" <<'EOF'
namespace chgdemo

pub service Greet {
    fn hello() -> i64
}

pub layer Greet.Plain: Greet {
    fn hello() -> i64 { 2 }
}

pub fn main() -> i64 {
    let cfg = Config { value: 1 }
    let g = provide { Greet.Plain } { Greet.hello() }
    used_a(1) + call_bump(cfg) + g
}

pub fn other_caller() -> i64 {
    used_b(2)
}
EOF
expect 0 impact --changed-since HEAD "$chg" --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.deepEqual(doc.targets.map(t => t.name), ["chgdemo.Greet.Plain"]);
    assert(doc.callers.some(c => c.name === "chgdemo.main"));
    assert(!doc.targets.some(t => t.name === "chgdemo.Greet"));
' <"$tmp/out"
git -C "$chg" checkout -q -- main.blood

# Ancestor directory symlink containing a changed .blood file fails closed (exit 2, empty stdout)
mkdir -p "$chg/sub/deep" "$tmp/ext_dir"
cat >"$chg/sub/deep/item.blood" <<'EOF'
namespace chgdemo

pub fn deep_fn() -> i64 { 1 }
EOF
git -C "$chg" add sub/deep/item.blood
git -C "$chg" commit -q -m add-deep
cp "$chg/sub/deep/item.blood" "$tmp/ext_dir/item.blood"
rm -rf "$chg/sub/deep"
ln -s "$tmp/ext_dir" "$chg/sub/deep"
expect 2 impact --changed-since HEAD "$chg" --format json
grep -q 'unsupported working-tree entry' "$tmp/err"

# --read-only-store succeeds against a checked store and sets scope.read_only_store
ro="$tmp/ro impact"
mkdir "$ro"
cat >"$ro/package.blood" <<'EOF'
Package {
    name: "rodemo"
    src: "."
    entry: "rodemo.main"
}
EOF
cat >"$ro/main.blood" <<'EOF'
namespace rodemo

pub fn helper(x: i64) -> i64 { x + 1 }

pub fn main() -> i64 { helper(1) }
EOF
(cd "$ro" && blood check >/dev/null 2>&1)
expect 0 impact rodemo.helper "$ro" --read-only-store --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.scope.read_only_store, true);
' <"$tmp/out"
expect 0 impact rodemo.helper "$ro" --read-only-store
grep -q '; read-only store' "$tmp/out"
printf '\npub fn added() -> i64 { 2 }\n' >>"$ro/main.blood"
expect 2 impact rodemo.helper "$ro" --read-only-store --format json
grep -q 'refused --read-only-store' "$tmp/err"

echo "Urubu impact integration checks passed"