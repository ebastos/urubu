#!/usr/bin/env bash
# Run all areas or pass area names: reachability dependencies source history.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/urubu-advanced.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
blood build -o "$tmp/urubu"
fixtures=tests/advanced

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

# Assert the exact multiset, including no extra findings for negative cases.
findings() {
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert.equal(doc.schema_version, 1);
        assert.deepEqual(doc.findings.map(f => f.rule).sort(), process.argv.slice(1).sort());
        for (const f of doc.findings) {
            if (f.rule === "D006") assert.deepEqual([f.path, f.symbol], ["app/package.blood", "helper"]);
            if (f.rule === "M005") assert.match(f.symbol, /(^|\.)scaled$/);
            if (f.rule === "M009") assert.equal(f.line, 22);
            if (f.rule === "H001") {
                assert.match(f.symbol, /(^|\.)decisions$/);
                assert.deepEqual([f.actual, f.limit], [4, 3]);
            }
            if (f.rule === "H002") {
                assert.match(f.symbol, /(^|\.)duplicate$/);
                assert.deepEqual([f.path, f.actual], ["main.blood", 1]);
            }
            if (f.rule === "H003") {
                assert.equal(f.path, "stable.blood");
                assert.match(f.symbol, /(^|\.)formerly_live$/);
            }
            if (f.rule === "H008") {
                assert.equal(f.path, "stable.blood");
                assert.match(f.symbol, /(^|\.)tested_live$/);
                assert.deepEqual([f.actual, f.limit, f.severity], [0, 0, "warning"]);
            }
            if (f.rule === "H010") {
                assert.deepEqual([f.path, f.symbol, f.actual], ["main.blood", "copy", 1]);
                assert.match(f.message, /Related: .*seed/);
            }
            if (f.rule === "H016") {
                assert.deepEqual([f.path, f.symbol, f.severity], ["a_stable.blood", "first", "info"]);
                assert.ok(f.actual >= 70);
                assert.match(f.message, /main\.blood:\d+ \(second\)/);
            }
            if (f.rule === "H012") {
                assert.ok(["api", "positive"].some(n => f.symbol.endsWith("." + n)));
                assert.deepEqual([f.actual, f.limit], [1, 0]);
            }
            if (f.rule === "H013") {
                assert.ok(["api", "helper"].some(n => f.symbol.endsWith("." + n)));
                assert.equal(f.path, "main.blood");
            }
            if (f.rule === "H014") {
                assert.ok(["removed", "demoted"].some(n => f.symbol.endsWith("." + n)));
                assert.deepEqual([f.actual, f.limit], [1, 0]);
            }
            if (f.rule === "H017") {
                assert.deepEqual([f.path, f.symbol, f.actual, f.limit], ["package.blood", "fixture", 2, 0]);
                assert.match(f.message, /caps: \.Env/);
                assert.match(f.message, /test_caps: \.Process/);
            }
            if (f.rule === "H018") {
                assert.deepEqual([f.path, f.symbol, f.actual, f.limit, f.severity], ["app/package.blood", "lib", 1, 0, "warning"]);
                assert.match(f.message, /caps: \.Env/);
            }
        }
    ' "$@" <"$tmp/out"
}

reachability() {
    local app="$tmp/dead chain" rules=D003,D004,D005
    mkdir -p "$app/archive"
    cp tests/package.txt "$app/package.blood"
    cp tests/main.txt "$app/main.blood"
    cp "$fixtures/archive.txt" "$app/archive/old.blood"
    expect 1 check "$app" --select "$rules" --fail-on info
    findings D003 D004 D005
    # Wiring the public root makes the entire chain live.
    cp "$fixtures/live.txt" "$app/main.blood"
    expect 0 check "$app" --select "$rules" --fail-on info
    findings
}

dependencies() {
    local ws="$tmp/local workspace" variant
    mkdir -p "$ws/app/src" "$ws/lib/src"
    cp "$fixtures/workspace.txt" "$ws/workspace.blood"
    cp "$fixtures/app.txt" "$ws/app/package.blood"
    cp "$fixtures/lib.txt" "$ws/lib/package.blood"
    cp "$fixtures/helper.txt" "$ws/lib/src/lib.blood"
    cp "$fixtures/unused.txt" "$ws/app/src/main.blood"
    expect 1 check "$ws" --select D006 --fail-on info
    findings D006
    for variant in used ambiguous; do
        cp "$fixtures/$variant.txt" "$ws/app/src/main.blood"
        expect 0 check "$ws" --select D006 --fail-on info
        findings
    done
    cp "$fixtures/unused.txt" "$ws/app/src/main.blood"
    cp "$fixtures/usage_tests.txt" "$ws/app/src/usage_tests.blood"
    expect 0 check "$ws" --select D006 --fail-on info
    findings
}

source_rules() {
    local app="$tmp/source rules" rules=R003,M005,M009
    mkdir "$app"
    cp tests/package.txt "$app/package.blood"
    cp "$fixtures/source.txt" "$app/main.blood"
    expect 1 check "$app" --select "$rules" --fail-on info
    findings R003 M005 M009
    # A changed body, two distinct callers and a sibling before the inner if.
    cp "$fixtures/control.txt" "$app/main.blood"
    expect 0 check "$app" --select "$rules" --fail-on info
    findings
}

snapshot() {
    git -C "$1" -c user.name=Fixture -c user.email=fixture@example.invalid \
        commit-tree "$(git -C "$1" write-tree)" -m fixture
}

history_rules() {
    local app="$tmp/history comparison" rules=H001,H002,H003,H008 bad linked before after
    local -x TMPDIR="$tmp/scratch"
    mkdir "$TMPDIR"
    unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
    git init -q "$app"
    cp tests/package.txt "$app/package.blood"
    cp "$fixtures/stable.txt" "$app/stable.blood"
    cp "$fixtures/tested_tests.txt" "$app/tested_tests.blood"
    cp tests/broken.txt "$app/main.blood"
    git -C "$app" add package.blood main.blood stable.blood tested_tests.blood
    bad=$(snapshot "$app")
    cp "$fixtures/before.txt" "$app/main.blood"
    git -C "$app" add main.blood
    ln -s stable.blood "$app/link.blood"
    git -C "$app" add link.blood
    linked=$(snapshot "$app")
    git -C "$app" rm -qf link.blood
    before=$(snapshot "$app")
    cp "$fixtures/after.txt" "$app/main.blood"
    git -C "$app" add main.blood
    after=$(snapshot "$app")

    # New copy sorts before the original; the newly dead function did not move.
    expect 1 diff "$before" "$app" --select "$rules" --fail-on info
    findings H001 H002 H003 H008

    # Grouped JSON keeps the regression gate and adds structured changes.
    local v2status=0
    "$tmp/urubu" diff "$before" "$app" --select "$rules" --fail-on info --format json-v2 >"$tmp/v2" 2>"$tmp/err" || v2status=$?
    if [[ $v2status != 1 ]]; then
        printf 'Expected grouped regression exit 1, got %s\n' "$v2status" >&2
        cat "$tmp/v2" "$tmp/err" >&2
        exit 1
    fi
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert.equal(doc.schema_version, 2);
        assert.equal(doc.cli_command, "diff");
        assert.equal(doc.scope.command, "diff");
        assert.equal(doc.coverage.git, true);
        assert.equal(doc.gate_reached, true);
        const groups = new Map(doc.groups.map(g => [g.rule, g]));
        assert.deepEqual([groups.get("H001").before, groups.get("H001").after], [1, 5]);
        assert.deepEqual([groups.get("H002").before, groups.get("H002").after], [0, 1]);
        assert.equal(groups.get("H003").before_state, "reachable");
        assert.equal(groups.get("H003").after_state, "unreachable");
        assert.equal(groups.get("H008").before_state, "production-reachable");
        assert.equal(groups.get("H008").after_state, "test-only");
        assert.deepEqual(groups.get("H001").provenance, ["compiler", "git"]);
        assert.deepEqual(groups.get("H008").provenance, ["compiler", "git"]);
        const h001 = groups.get("H001").evidence.find(e => e.rule === "H001");
        assert.deepEqual([h001.before, h001.after], [1, 5]);
    ' <"$tmp/v2"
    expect 0 baseline create "$app" --changed-since "$before" --select "$rules" -o "$tmp/debt.json"
    expect 0 diff "$before" "$app" --select "$rules" --baseline "$tmp/debt.json" --fail-on info
    findings
    expect 0 diff "$after" "$app" --select "$rules" --fail-on info
    findings
    expect 2 diff "$bad" "$app" --select "$rules" --fail-on never
    expect 2 diff "$linked" "$app" --select "$rules" --fail-on never
    expect 2 diff missing-ref "$app" --select "$rules" --fail-on never
    expect 2 check "$app" --select "$rules" --fail-on never
    test -z "$(find "$TMPDIR" -name '.urubu.blood-tmp-*' -print -quit)"
    cmp "$fixtures/after.txt" "$app/main.blood"
    cmp "$fixtures/stable.txt" "$app/stable.blood"
    test "$(git -C "$app" write-tree)" = "$(git -C "$app" rev-parse "$after^{tree}")"
}

boundary_history() {
    local app="$tmp/boundary history" base current
    mkdir -p "$app/app/src" "$app/lib/src"
    git init -q "$app"
    cp "$fixtures/workspace.txt" "$app/workspace.blood"
    cp "$fixtures/app.txt" "$app/app/package.blood"
    cp "$fixtures/lib.txt" "$app/lib/package.blood"
    cp "$fixtures/helper.txt" "$app/lib/src/lib.blood"
    cp "$fixtures/unused.txt" "$app/app/src/main.blood"
    git -C "$app" add .
    base=$(snapshot "$app")
    cp "$fixtures/used.txt" "$app/app/src/main.blood"
    printf '%s\n' '{"architecture":{"boundaries":[{"from":"app/src","forbid":["lib/src"]}]}}' >"$app/urubu.json"

    # The new cross-module edge is visible to both ordinary diff and review.
    expect 1 diff "$base" "$app" --select H011
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert.equal(doc.schema_version, 1);
        assert.deepEqual(doc.findings.map(f => [f.rule, f.path, f.symbol, f.actual, f.severity]),
            [["H011", "app/src", "app/src -> lib/src", 1, "error"]]);
    ' <"$tmp/out"
    expect 1 review "$app" --base "$base" --select H011
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert.deepEqual(doc.findings.map(f => [f.rule, f.path, f.symbol]),
            [["H011", "app/src", "app/src -> lib/src"]]);
    ' <"$tmp/out"

    # An edge already present in the base is not a regression.
    git -C "$app" add app/src/main.blood urubu.json
    current=$(snapshot "$app")
    expect 0 diff "$current" "$app" --select H011 --fail-on warning
    findings
    # Exclusions apply to the dependency endpoints.
    printf '%s\n' '{"project":{"exclude":["app/src"]},"architecture":{"boundaries":[{"from":"app/src","forbid":["lib/src"]}]}}' >"$app/urubu.json"
    expect 0 diff "$base" "$app" --select H011 --fail-on warning
    findings
    expect 2 check "$app" --select H011 --fail-on never
}

added_complexity() {
    local app="$tmp/new function complexity" before
    mkdir "$app"
    unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
    git init -q "$app"
    cp tests/package.txt "$app/package.blood"
    cp "$fixtures/added_before.txt" "$app/main.blood"
    git -C "$app" add package.blood main.blood
    before=$(snapshot "$app")
    cp "$fixtures/added_after.txt" "$app/main.blood"
    git -C "$app" add main.blood
    printf '%s\n' '{"rules":{"C001":{"max":2}}}' >"$tmp/c001-two.json"
    printf '%s\n' '{"rules":{"C001":{"max":3}}}' >"$tmp/c001-three.json"
    printf '%s\n' '{"rules":{"H009":{"max":2}}}' >"$tmp/h009-bad.json"

    expect 1 diff "$before" "$app" --config "$tmp/c001-two.json" --select H009 --fail-on warning
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert.equal(doc.schema_version, 1);
        assert.deepEqual(doc.findings.map(f => f.rule), ["H009"]);
        const f = doc.findings[0];
        assert.deepEqual([f.path, f.symbol, f.actual, f.limit], ["main.blood", "fixture.added", 3, 2]);
        assert.match(f.message, /C001 limit 2/);
    ' <"$tmp/out"

    local v2status=0
    "$tmp/urubu" diff "$before" "$app" --config "$tmp/c001-two.json" --select H009 \
        --fail-on warning --format json-v2 >"$tmp/v2" 2>"$tmp/err" || v2status=$?
    if [[ $v2status != 1 ]]; then
        printf 'Expected H009 grouped exit 1, got %s\n' "$v2status" >&2
        cat "$tmp/v2" "$tmp/err" >&2
        exit 1
    fi
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        const group = doc.groups.find(g => g.rule === "H009");
        assert(group);
        assert.deepEqual([group.before, group.after], [0, 3]);
        assert.deepEqual([group.before_state, group.after_state], ["absent", "added"]);
        assert.deepEqual(group.provenance, ["compiler", "git"]);
        assert.deepEqual(group.guidance.map(g => g.rule), ["H009"]);
    ' <"$tmp/v2"

    # The existing function still uses H001; the new one is not lost or
    # reported as ordinary growth.
    expect 1 diff "$before" "$app" --config "$tmp/c001-two.json" --select H001,H009 --fail-on warning
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert.deepEqual(doc.findings.map(f => f.rule).sort(), ["H001", "H009"]);
        const h001 = doc.findings.find(f => f.rule === "H001");
        const h009 = doc.findings.find(f => f.rule === "H009");
        assert.deepEqual([h001.symbol, h001.actual, h001.limit], ["fixture.existing", 4, 3]);
        assert.deepEqual([h009.symbol, h009.actual, h009.limit], ["fixture.added", 3, 2]);
    ' <"$tmp/out"

    # Equality passes: added has complexity 3, exactly the C001 maximum.
    expect 0 diff "$before" "$app" --config "$tmp/c001-three.json" --select H009 --fail-on warning
    findings
    expect 2 check "$app" --select H009 --fail-on never
    expect 2 diff "$before" "$app" --config "$tmp/h009-bad.json" --select H009 --fail-on never
    cmp "$fixtures/added_after.txt" "$app/main.blood"
}

review_regressions() {
    local app="$tmp/review regressions" base
    mkdir "$app"
    git init -q "$app"
    cp tests/package.txt "$app/package.blood"
    cp tests/advanced/before.txt "$app/main.blood"
    cp tests/advanced/stable.txt "$app/stable.blood"
    cp tests/advanced/tested_tests.txt "$app/tested_tests.blood"
    git -C "$app" add package.blood main.blood stable.blood tested_tests.blood
    base=$(snapshot "$app")
    cp tests/advanced/after.txt "$app/main.blood"
    cat >"$app/orphan.blood" <<'EOF'
namespace fixture

priv fn orphan() -> i64 { 1 }
EOF
    cat >"$app/ignored.blood" <<'EOF'
namespace fixture

priv fn ignored_orphan() -> i64 { 2 }
EOF
    printf 'ignored.blood\n' >"$app/.gitignore"

    # Review includes a new untracked file and an unchanged file whose last
    # caller disappeared. The ignored untracked file stays out of scope.
    expect 1 review "$app" --base "$base" --select H003
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert.equal(doc.schema_version, 1);
        assert.equal(doc.count, doc.findings.length);
        assert.deepEqual(doc.findings.map(f => f.rule), ["H003", "H003"]);
        assert.deepEqual(doc.findings.map(f => f.path), ["orphan.blood", "stable.blood"]);
        assert.match(doc.findings[0].symbol, /(^|\.)orphan$/);
        assert.match(doc.findings[0].message, /New definition/);
        assert.match(doc.findings[1].symbol, /(^|\.)formerly_live$/);
        assert.match(doc.findings[1].message, /Previously reachable/);
    ' <"$tmp/out"

    # H008 uses the shared historical list too; the review default gate is
    # warning, so all four historical warnings block.
    expect 1 review "$app" --base "$base" --select H001,H002,H003,H008 --fail-on warning
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert.deepEqual(doc.findings.map(f => f.rule).sort(),
            ["H001", "H002", "H003", "H003", "H008"]);
        const one = rule => doc.findings.find(f => f.rule === rule);
        assert.match(one("H001").symbol, /(^|\.)decisions$/);
        assert.deepEqual([one("H001").actual, one("H001").limit], [4, 3]);
        assert.deepEqual([one("H002").path, one("H002").actual], ["main.blood", 1]);
        assert.deepEqual([one("H008").path, one("H008").symbol, one("H008").severity],
            ["stable.blood", "fixture.tested_live", "warning"]);
        assert.deepEqual(doc.findings.filter(f => f.rule === "H003").map(f => f.path).sort(),
            ["orphan.blood", "stable.blood"]);
    ' <"$tmp/out"

    # Review's human default is the grouped report; explicit JSON stays v1.
    "$tmp/urubu" review "$app" --base "$base" --select H003 --fail-on never >"$tmp/review-grouped" 2>"$tmp/err"
    grep -q "^Urubu: .* groups (.* findings" "$tmp/review-grouped"
    grep -q "scope: review" "$tmp/review-grouped"
    grep -q "coverage: compiler, lexical, git" "$tmp/review-grouped"
    "$tmp/urubu" review "$app" --base "$base" --select H003 --fail-on never --format json >"$tmp/review-v1" 2>"$tmp/err"
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert.equal(doc.schema_version, 1);
        for (const f of doc.findings) {
            assert.deepEqual(Object.keys(f).sort(),
                ["actual", "column", "limit", "line", "message", "path", "rule", "severity", "symbol"]);
        }
    ' <"$tmp/review-v1"

    # Ordinary diff keeps its historical scope: untracked files stay out.
    expect 1 diff "$base" "$app" --select H003
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert.deepEqual(doc.findings.map(f => f.path), ["stable.blood"]);
    ' <"$tmp/out"
}

review_untracked_clones() {
    local app="$tmp/review clones" base
    mkdir "$app"
    git init -q "$app"
    cp tests/package.txt "$app/package.blood"
    cp tests/main.txt "$app/main.blood"
    cp tests/advanced/stable.txt "$app/stable.blood"
    git -C "$app" add package.blood main.blood stable.blood
    base=$(snapshot "$app")
    cat >"$app/extra.blood" <<'EOF'
namespace fixture

fn extra(x: i64) -> i64 {
    let y = x * 2
    y = y + 3
    y = y * x
    y = y - 5
    y = y + x
    y = y * 2
    y = y - x
    y = y + 7
    y = y * 3
    y = y + x
    y
}
EOF
    sed 's/fn extra(/fn ignored_extra(/' "$app/extra.blood" >"$app/ignored.blood"
    printf 'ignored.blood\n' >"$app/.gitignore"

    # H002 is a warning, so review's default gate must be warning. The
    # nonignored untracked copy counts, the ignored copy does not.
    expect 1 review "$app" --base "$base" --select H002
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert.equal(doc.schema_version, 1);
        assert.equal(doc.findings.length, 1);
        assert.deepEqual([doc.findings[0].rule, doc.findings[0].path, doc.findings[0].actual],
            ["H002", "extra.blood", 1]);
        assert.equal(doc.findings[0].severity, "warning");
    ' <"$tmp/out"
    expect 0 review "$app" --base "$base" --select H002 --fail-on error
    printf 'ignored.blood\nextra.blood\n' >"$app/.gitignore"
    expect 0 review "$app" --base "$base" --select H002
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert.deepEqual(doc.findings, []);
    ' <"$tmp/out"
}

review_policy_and_errors() {
    local app="$tmp/review policy" base
    mkdir "$app"
    git init -q "$app"
    cp tests/package.txt "$app/package.blood"
    cp tests/main.txt "$app/main.blood"
    cp tests/advanced/stable.txt "$app/stable.blood"
    git -C "$app" add package.blood main.blood stable.blood
    base=$(snapshot "$app")
    cat >"$app/orphan.blood" <<'EOF'
namespace fixture

priv fn orphan() -> i64 { 1 }
EOF
    printf '%s\n' '{"rules":{"H003":"off"}}' >"$app/urubu.json"
    # H015 audits the deliberate weakening even though H003 itself is off.
    expect 1 review "$app" --base "$base" --fail-on warning
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert.deepEqual(doc.findings.map(f => [f.rule, f.path, f.symbol]),
            [["H015", "urubu.json", "H003"]]);
    ' <"$tmp/out"
    printf '%s\n' '{"rules":{"H003":"off","H015":"off"}}' >"$app/urubu.json"
    # H015 was enabled at the base, so disabling it cannot hide the audit.
    expect 1 review "$app" --base "$base"
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert.deepEqual(doc.findings.map(f => [f.rule, f.path, f.symbol]), [
            ["H015", "urubu.json", "H003"],
            ["H015", "urubu.json", "H015"],
        ]);
    ' <"$tmp/out"
    printf '%s\n' '{"rules":{"H015":"off"},"project":{"exclude":["orphan.blood"]}}' >"$app/urubu.json"
    expect 1 review "$app" --base "$base"
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert.deepEqual(doc.findings.map(f => [f.rule, f.path, f.symbol]), [
            ["H015", "orphan.blood", "project.exclude"],
            ["H015", "urubu.json", "H015"],
        ]);
    ' <"$tmp/out"
    # A review with no enabled historical rule is an analysis/configuration
    # error, not a clean result. Explicitly selecting an off rule is too.
    printf '%s\n' '{"rules":{"H":"off"}}' >"$app/urubu.json"
    expect 2 review "$app" --base "$base"
    printf '%s\n' '{"rules":{"H003":"off"}}' >"$app/urubu.json"
    expect 2 review "$app" --base "$base" --ignore H
    expect 2 review "$app" --base missing-ref
    expect 2 review "$app" --base A..B
}

clone_history_rules() {
    local app="$tmp/clone history" before
    mkdir "$app"
    cp tests/package.txt "$app/package.blood"
    cp "$fixtures/clone_stable.txt" "$app/a_stable.blood"
    cp "$fixtures/clone_before.txt" "$app/main.blood"
    printf '%s\n' '{"rules":{"R001":{"max":20}}}' >"$app/urubu.json"
    git init -q "$app"
    git -C "$app" add package.blood urubu.json a_stable.blood main.blood
    before=$(snapshot "$app")
    cp "$fixtures/clone_after.txt" "$app/main.blood"
    git -C "$app" add main.blood
    expect 1 diff "$before" "$app" --select H010,H016 --fail-on info
    findings H010 H016

    local v2status=0
    "$tmp/urubu" diff "$before" "$app" --select H010,H016 --fail-on warning --format json-v2 >"$tmp/v2" 2>"$tmp/err" || v2status=$?
    if [[ $v2status != 1 ]]; then
        printf 'Expected clone grouped exit 1, got %s\n' "$v2status" >&2
        cat "$tmp/v2" "$tmp/err" >&2
        exit 1
    fi
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        const groups = new Map(doc.groups.map(g => [g.rule, g]));
        const h010 = groups.get("H010");
        const h016 = groups.get("H016");
        assert(h010 && h016);
        assert.deepEqual([h010.before, h010.after], [0, 1]);
        assert.deepEqual(h010.provenance, ["lexical", "git"]);
        assert(h010.related.some(r => r.symbol === "seed" && r.path === "a_stable.blood"));
        assert(h010.related.every(r => r.kind === "clone-related"));
        assert.deepEqual([h016.before_state, h016.after_state], ["identical", "divergent"]);
        assert(h016.related.some(r => r.symbol === "second" && r.path === "main.blood"));
        assert.equal(h016.regression, true);
        assert.equal(h016.blocker, false);
    ' <"$tmp/v2"

    expect 1 review "$app" --base "$before" --select H010,H016 --fail-on info
    findings H010 H016
    # H016 is informational: it is visible but does not fail a warning gate.
    expect 0 diff "$before" "$app" --select H016 --fail-on warning
    findings H016
    cp tests/broken.txt "$app/main.blood"
    expect 2 diff "$before" "$app" --select H010,H016 --fail-on never
    cmp tests/broken.txt "$app/main.blood"
    cp "$fixtures/clone_after.txt" "$app/main.blood"
}

contracts() {
    local app="$tmp/contract comparison" bad before
    local -x TMPDIR="$tmp/contract-scratch"
    mkdir "$TMPDIR"
    unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
    git init -q "$app"
    cp "$fixtures/contract_old_package.txt" "$app/package.blood"
    cp tests/broken.txt "$app/main.blood"
    git -C "$app" add package.blood main.blood
    bad=$(snapshot "$app")
    cp "$fixtures/contract_before.txt" "$app/main.blood"
    git -C "$app" add package.blood main.blood
    before=$(snapshot "$app")
    cp "$fixtures/contract_new_package.txt" "$app/package.blood"
    cp "$fixtures/contract_after.txt" "$app/main.blood"
    git -C "$app" add package.blood main.blood

    # Formatting, a needs replacement and narrowing do not report. H012
    # follows ownership and requires; H013 includes the private helper.
    expect 1 diff "$before" "$app" --select H012,H013,H014,H017 --fail-on info
    findings H012 H012 H013 H013 H014 H014 H017
    expect 0 baseline create "$app" --changed-since "$before" --select H012,H013,H014,H017 -o "$tmp/contract-debt.json"
    expect 0 diff "$before" "$app" --select H012,H013,H014,H017 --baseline "$tmp/contract-debt.json" --fail-on info
    findings
    expect 2 diff "$bad" "$app" --select H012,H013,H014,H017 --fail-on never
    expect 2 check "$app" --select H012 --fail-on never

    # H017 reads manifests only, so broken historical source is irrelevant.
    expect 1 diff "$bad" "$app" --select H017 --fail-on info
    findings H017
    # Standalone H012 and the default review share the same captured
    # current/historical compiler evidence.
    expect 1 review "$app" --base "$before" --select H012 --fail-on info
    findings H012 H012
    expect 1 review "$app" --base "$before" --fail-on info
    findings H012 H012 H013 H013 H014 H014 H017

    # Ordinary diff does not request historical contract analysis.
    expect 0 diff "$before" "$app" --fail-on never
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert.equal(doc.schema_version, 1);
        assert.equal(doc.findings.some(f => ["H012", "H013", "H014", "H017"].includes(f.rule)), false);
    ' <"$tmp/out"
    test -z "$(find "$TMPDIR" -name '.urubu.blood-tmp-*' -print -quit)"
}

policy_history() {
    local app="$tmp/policy history" before moved base
    local -x TMPDIR="$tmp/policy-scratch"
    mkdir -p "$TMPDIR" "$app/legacy"
    unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
    git init -q "$app"
    snap() {
        git -C "$1" -c user.name=Fixture -c user.email=fixture@example.invalid \
            commit-tree "$(git -C "$1" write-tree)" -m fixture
    }
    cp tests/package.txt "$app/package.blood"
    cat >"$app/main.blood" <<'EOF'
namespace fixture

fn helper(x: i64) -> i64 { x + 1 }

pub fn main() {
    if helper(1) > 0 { return }
}
EOF
    cat >"$app/legacy/old.blood" <<'EOF'
namespace fixture.legacy

fn old_helper(x: i64) -> i64 { x + 2 }
EOF
    cat >"$app/urubu.json" <<'EOF'
{
  "rules": {"C001": {"max": 10, "severity": "error"}, "M008": "warning"},
  "project": {"exclude": ["vendor/**"]},
  "architecture": {"boundaries": [{"from": "app", "forbid": ["db", "net"]}]}
}
EOF
    git -C "$app" add .
    before=$(snap "$app")
    cat >"$app/main.blood" <<'EOF'
namespace fixture

// urubu:ignore C001 - keep helper together
fn helper(x: i64) -> i64 { x + 1 }

pub fn main() {
    if helper(1) > 0 { return }
}
EOF
    cat >"$app/legacy/old.blood" <<'EOF'
namespace fixture.legacy

// urubu:ignore C001 - legacy exception
fn old_helper(x: i64) -> i64 { x + 2 }
EOF
    cat >"$app/urubu.json" <<'EOF'
{
  "rules": {"C001": {"max": 20, "severity": "warning"}, "M008": "off"},
  "project": {"exclude": ["vendor/**", "legacy/**"]},
  "architecture": {"boundaries": [{"from": "app", "forbid": ["db"]}]}
}
EOF
    git -C "$app" add .
    expect 1 diff "$before" "$app" --select H015 --fail-on warning
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert.equal(doc.schema_version, 1);
        assert(doc.findings.length > 0);
        assert(doc.findings.every(f => f.rule === "H015"));
        const paths = new Set(doc.findings.map(f => f.path));
        const symbols = new Set(doc.findings.map(f => f.symbol));
        // The new exclusion must not hide its own evidence in legacy/old.blood.
        assert(paths.has("legacy/old.blood"));
        assert(paths.has("main.blood"));
        assert(paths.has("urubu.json"));
        assert(symbols.has("C001"));
        assert(symbols.has("M008"));
        assert(symbols.has("app -> net"));
    ' <"$tmp/out"
    expect 1 diff "$before" "$app" --compare --select H015 --fail-on warning
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert(doc.findings.length > 0);
        assert(doc.findings.every(f => f.rule === "H015"));
    ' <"$tmp/out"

    # Movement within one function is not a new suppression; moving to another
    # function is. Suppression-looking string text is not a directive.
    local move="$tmp/policy movement"
    mkdir -p "$move"
    cp tests/package.txt "$move/package.blood"
    cat >"$move/main.blood" <<'EOF'
namespace fixture

fn a(x: i64) -> i64 { x + 1 }
fn b(x: i64) -> i64 { x + 2 }

pub fn main() {
    if a(1) + b(2) > 0 { return }
}
EOF
    printf '%s\n' '{"rules":{}}' >"$move/urubu.json"
    git init -q "$move"
    git -C "$move" add .
    base=$(snap "$move")
    cat >"$move/main.blood" <<'EOF'
namespace fixture

fn a(x: i64) -> i64 {
    let s = "// urubu:ignore C001 - fake"
    if s.len() > 0 { return x + 1 }
    x
}
fn b(x: i64) -> i64 { x + 2 }

pub fn main() {
    if a(1) + b(2) > 0 { return }
}
EOF
    git -C "$move" add .
    expect 0 diff "$base" "$move" --select H015 --fail-on warning
    findings
    cat >"$move/main.blood" <<'EOF'
namespace fixture

fn a(x: i64) -> i64 {
    // urubu:ignore C001 - reason
    x + 1
}
fn b(x: i64) -> i64 { x + 2 }

pub fn main() {
    if a(1) + b(2) > 0 { return }
}
EOF
    git -C "$move" add .
    moved=$(snap "$move")
    cat >"$move/main.blood" <<'EOF'
namespace fixture

fn a(x: i64) -> i64 {
    x + 1 // urubu:ignore C001 - reason
}
fn b(x: i64) -> i64 { x + 2 }

pub fn main() {
    if a(1) + b(2) > 0 { return }
}
EOF
    git -C "$move" add .
    expect 0 diff "$moved" "$move" --select H015 --fail-on warning
    findings
    cat >"$move/main.blood" <<'EOF'
namespace fixture

fn a(x: i64) -> i64 { x + 1 }
// urubu:ignore C001 - reason
fn b(x: i64) -> i64 { x + 2 }

pub fn main() {
    if a(1) + b(2) > 0 { return }
}
EOF
    git -C "$move" add .
    expect 1 diff "$moved" "$move" --select H015 --fail-on warning
    findings H015

    # A malformed historical policy is an analysis failure, not a clean run.
    local bad="$tmp/policy malformed"
    mkdir -p "$bad"
    cp tests/package.txt "$bad/package.blood"
    cp tests/main.txt "$bad/main.blood"
    printf '{\n' >"$bad/urubu.json"
    git init -q "$bad"
    git -C "$bad" add .
    base=$(snap "$bad")
    printf '%s\n' '{"rules":{}}' >"$bad/urubu.json"
    git -C "$bad" add .
    expect 2 diff "$base" "$bad" --select H015 --fail-on never
    grep -q "historical urubu.json" "$tmp/err"
}

policy_guard() {
    # A current H015=off/info may not suppress the audit of its own relaxation.
    local app="$tmp/policy self guard" base
    local -x TMPDIR="$tmp/policy-guard-scratch"
    mkdir -p "$TMPDIR" "$app"
    unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
    cp tests/package.txt "$app/package.blood"
    cp tests/main.txt "$app/main.blood"
    git init -q "$app"
    git -C "$app" add .
    base=$(snapshot "$app")
    cat >"$app/hidden.blood" <<'EOF'
namespace fixture

// TODO: hidden by policy
fn hidden() -> i64 { 1 }
EOF
    printf '%s\n' '{"rules":{"H015":"off","C001":"off"},"project":{"exclude":["**"]}}' >"$app/urubu.json"
    expect 1 review "$app" --base "$base"
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        const keys = new Set(doc.findings.map(f => `${f.rule}:${f.path}:${f.symbol}`));
        assert(keys.has("H015:urubu.json:H015"));
        assert(keys.has("H015:urubu.json:C001"));
        assert(keys.has("H015:hidden.blood:project.exclude"));
        assert(keys.has("H015:main.blood:project.exclude"));
        assert(doc.findings.every(f => f.severity === "warning"));
    ' <"$tmp/out"
    expect 0 review "$app" --base "$base" --severity error
    expect 0 review "$app" --base "$base" --ignore H015
    expect 0 review "$app" --base "$base" --select H001
    expect 1 diff "$base" "$app" --compare --fail-on warning
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert(doc.findings.some(f => f.rule === "H015" && f.symbol === "H015"));
        assert(doc.findings.some(f => f.rule === "H015" && f.symbol === "C001"));
        assert(!doc.findings.some(f => f.path === "hidden.blood"));
    ' <"$tmp/out"

    # Removed boundaries stay visible even when the new policy excludes all.
    local boundaries="$tmp/policy boundary guard"
    mkdir -p "$boundaries"
    cp tests/package.txt "$boundaries/package.blood"
    cp tests/main.txt "$boundaries/main.blood"
    printf '%s\n' '{"architecture":{"boundaries":[{"from":"app","forbid":["db"]}]}}' >"$boundaries/urubu.json"
    git init -q "$boundaries"
    git -C "$boundaries" add .
    base=$(snapshot "$boundaries")
    printf '%s\n' '{"rules":{"H015":"off"},"project":{"exclude":["**"]},"architecture":{"boundaries":[]}}' >"$boundaries/urubu.json"
    expect 1 review "$boundaries" --base "$base"
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert(doc.findings.some(f => f.rule === "H015" && f.symbol === "app -> db"));
        assert(doc.findings.some(f => f.rule === "H015" && f.symbol === "H015"));
    ' <"$tmp/out"

    # H015 already disabled in the base is not resurrected by the self-audit.
    local prior="$tmp/policy prior off"
    local all_h='"H001":"off","H002":"off","H003":"off","H008":"off","H009":"off","H010":"off","H011":"off","H012":"off","H013":"off","H014":"off","H015":"off","H016":"off","H017":"off","H018":"off","H019":"off","H020":"off","H021":"off","H022":"off","H023":"off","H024":"off"'
    mkdir -p "$prior"
    cp tests/package.txt "$prior/package.blood"
    cp tests/main.txt "$prior/main.blood"
    printf '{"rules":{%s}}\n' "$all_h" >"$prior/urubu.json"
    git init -q "$prior"
    git -C "$prior" add .
    base=$(snapshot "$prior")
    expect 2 review "$prior" --base "$base"
    expect 2 diff "$base" "$prior" --compare

    # Staged review uses the index policy and staged new paths for the
    # self-audit, never the worktree or a Git call in the temporary snapshot.
    local staged="$tmp/policy staged"
    mkdir -p "$staged"
    cp tests/package.txt "$staged/package.blood"
    cp tests/main.txt "$staged/main.blood"
    git init -q "$staged"
    git -C "$staged" add .
    base=$(snapshot "$staged")
    printf '%s\n' '{"rules":{"H003":"off","H015":"off"},"project":{"exclude":["fresh.blood"]}}' >"$staged/urubu.json"
    printf 'namespace fixture\n\nfn fresh() -> i64 { 1 }\n' >"$staged/fresh.blood"
    git -C "$staged" add urubu.json fresh.blood
    printf '%s\n' '{"rules":{"H003":"off","H015":"off","C001":"off"}}' >"$staged/urubu.json"
    expect 1 review "$staged" --staged --base "$base"
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        const keys = new Set(doc.findings.map(f => `${f.rule}:${f.path}:${f.symbol}`));
        assert(keys.has("H015:urubu.json:H003"));
        assert(keys.has("H015:urubu.json:H015"));
        assert(keys.has("H015:fresh.blood:project.exclude"));
        assert(!keys.has("H015:urubu.json:C001"));
        assert(doc.findings.every(f => f.severity === "warning"));
    ' <"$tmp/out"

    # Saved reviews and verify retain the same self-audit plan and findings.
    local saved="$tmp/policy saved"
    mkdir -p "$saved"
    cp tests/package.txt "$saved/package.blood"
    cp tests/main.txt "$saved/main.blood"
    git init -q "$saved"
    git -C "$saved" add .
    base=$(snapshot "$saved")
    printf '%s\n' '{"rules":{"H015":"off"}}' >"$saved/urubu.json"
    expect 1 review "$saved" --base "$base" --save "$tmp/policy-self-audit.json"
    expect 1 verify "$tmp/policy-self-audit.json"
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert.equal(doc.kind, "urubu.verify");
        assert(doc.findings.some(f => f.rule === "H015" && f.symbol === "H015"));
    ' <"$tmp/out"
}

if (( $# == 0 )); then set -- reachability dependencies source history review added-complexity boundaries clone_history contracts policy; fi
for area in "$@"; do
    case "$area" in
        reachability) reachability ;;
        dependencies) dependencies ;;
        source) source_rules ;;
        history) history_rules ;;
        review) review_regressions; review_untracked_clones; review_policy_and_errors ;;
        added-complexity) added_complexity ;;
        boundaries) boundary_history ;;
        clone_history) clone_history_rules ;;
        contracts) contracts ;;
        policy) policy_history; policy_guard ;;
        *) echo "unknown test area: $area" >&2; exit 2 ;;
    esac
    echo "Advanced checks passed: $area"
done
