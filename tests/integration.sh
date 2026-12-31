#!/usr/bin/env bash
# Run from any directory with Blood 0.0.28, Git and Node on PATH.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/urubu.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
app="$tmp/project with spaces"
mkdir "$app"
blood build -o "$tmp/urubu"

# Apply the default gate to Urubu itself without pinning its warning count.
"$tmp/urubu" check . --format json | node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.schema_version, 1);
    assert(Array.isArray(doc.findings));
    assert.deepEqual(doc.findings.filter(f => f.severity === "error"), []);
'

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

# Require exactly the expected findings (none when no rule is supplied).
json() {
    node -e '
        const assert = require("node:assert/strict");
        const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        assert.equal(doc.schema_version, 1);
        assert.deepEqual(doc.findings.map(f => f.rule), process.argv.slice(1));
        for (const f of doc.findings) {
            if (f.rule === "C001") assert.deepEqual([f.actual, f.limit], [2, 1]);
            if (f.rule === "D001") assert.deepEqual(
                [f.path, f.line, f.symbol], ["dead.blood", 3, "fixture.unused"]);
        }
    ' "$@" <"$tmp/out"
}

expect 2 check "$tmp/missing" --format json --fail-on never
cp tests/package.txt "$app/package.blood"
cp tests/main.txt "$app/main.blood"
expect 0 check "$app" --format json
json
expect 2 check "$app" --select C999 --format json --fail-on never
expect 2 check "$app" --baseline "$app/main.blood" --format json --fail-on never
cp tests/broken.txt "$app/broken.blood"
expect 2 check "$app" --format json --fail-on never
cmp tests/broken.txt "$app/broken.blood"
rm "$app/broken.blood"

config="$app/urubu.json"
expect 2 init "$app" -o "$config"
test ! -e "$config"
expect 0 init "$app"
test -s "$config"
cp "$config" "$tmp/original.json"
expect 2 init "$app"
cmp "$tmp/original.json" "$config"
expect 2 check "$app" -o "$app/main.blood"
cmp tests/main.txt "$app/main.blood"

printf '{' >"$config"
expect 2 check "$app" --format json --fail-on never
printf '%s\n' '{"rules":{"C001":{"max":2}}}' >"$config"
expect 0 complexity "$app" --format json --fail-on warning
json
printf '%s\n' '{"rules":{"C001":{"max":1}}}' >"$tmp/strict.json"
expect 1 complexity "$app" --config "$tmp/strict.json" --format json --fail-on warning
json C001

# Keep both snapshots inside the disposable repository, without touching HEAD.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
git -C "$app" init -q
snapshot() {
    git -C "$app" -c user.name=Fixture -c user.email=fixture@example.invalid \
        commit-tree "$(git -C "$app" write-tree)" -m fixture "$@"
}
git -C "$app" add main.blood package.blood
before=$(snapshot)
cp tests/dead.txt "$app/dead.blood"
git -C "$app" add dead.blood
after=$(snapshot -p "$before")
expect 1 dead "$app" --format json
json D001
cp "$tmp/out" "$tmp/expected"
expect 0 dead "$app" --format json --fail-on never
cmp "$tmp/expected" "$tmp/out"

# Grouped formats keep v1 intact and expose agent-oriented scope/coverage.
expect 0 check "$app" --format json --fail-on never
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.schema_version, 1);
    for (const f of doc.findings) {
        assert.deepEqual(Object.keys(f).sort(),
            ["actual", "column", "limit", "line", "message", "path", "rule", "severity", "symbol"]);
    }
' <"$tmp/out"
expect 0 dead "$app" --format json-v2 --fail-on never
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.schema_version, 2);
    assert.equal(doc.cli_command, "dead");
    assert.equal(doc.scope.command, "dead");
    assert.equal(doc.scope.family, "D");
    assert.equal(doc.coverage.compiler, true);
    assert.equal(doc.coverage.lexical, true);
    assert(doc.total >= 1 && doc.total_groups === doc.total);
    const group = doc.groups.find(g => g.rule === "D001");
    assert(group && /^g-/.test(group.id));
    assert(group.provenance.includes("compiler"));
    assert(group.guidance.some(g => g.rule === "D001"));
    assert(group.evidence.some(e => e.rule === "D001"));
' <"$tmp/out"

printf 'namespace fixture\npriv fn unused_two() -> i64 { 7 }\n' >"$app/extra.blood"
expect 0 check "$app" --select D --format json-v2 --limit 1 --fail-on never
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert(doc.total >= 2 && doc.total_findings >= 2);
    assert.equal(doc.shown, 1);
    assert.equal(doc.omitted, doc.total - 1);
    assert.equal(doc.omitted_groups, doc.omitted);
    assert.equal(doc.omitted_findings, doc.total_findings - doc.shown_findings);
    assert.equal(doc.gate_reached, false);
' <"$tmp/out"
expect 1 check "$app" --select D --format json-v2 --limit 1 --fail-on error
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.shown, 1);
    assert.equal(doc.gate_reached, true);
    assert(doc.gate.blocking_findings >= 2);
' <"$tmp/out"
expect 0 check "$app" --select D --format grouped --limit 1 --fail-on never
grep -q "Urubu:" "$tmp/out"
grep -q "omitted" "$tmp/out"
grep -q "scope: check" "$tmp/out"
grep -q "coverage: compiler, lexical" "$tmp/out"

# --limit is restricted to grouped output and query commands. The existing
# formats reject it rather than silently ignoring a truncation request.
for format in human json markdown sarif html; do
    expect 2 check "$app" --select D --format "$format" --limit 1 --fail-on never
    expect 2 check "$app" --select D --format "$format" --limit 0 --fail-on never
done
expect 2 check "$app" --format json-v2 --limit nope
expect 2 check "$app" --format json-v2 --limit -1
rm "$app/extra.blood"
expect 2 diff missing-ref "$app" --format json --fail-on never
expect 1 diff "$before" "$app" --select D001 --format json
json D001
printf '%s\n' '{"rules":{"H006":{"max":1}}}' >"$tmp/growth.json"
expect 1 diff "$before" "$app" --config "$tmp/growth.json" --select H006 --fail-on warning --format json
json H006
# Growth findings are opt-in, but stats keeps their measurements for a revision.
expect 0 diff "$before" "$app" --format json --fail-on never
node -e '
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    const rules = doc.findings.map(f => f.rule);
    require("node:assert")(!rules.includes("H006") && !rules.includes("H007"));
' <"$tmp/out"
expect 0 stats "$app" --changed-since "$before" --format json
node -e '
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    const rules = doc.findings.map(f => f.rule);
    require("node:assert")(rules.includes("H006") && !rules.includes("H007"));
' <"$tmp/out"
expect 0 diff "$after" "$app" --select D001 --format json
json
expect 0 baseline create "$app" --output "$tmp/baseline.json"
expect 0 check "$app" --baseline "$tmp/baseline.json" --format json
json

for format in markdown html sarif; do
    file="$tmp/report file.$format"
    expect 0 report "$app" --fail-on never --format "$format" --output "$file"
    test ! -s "$tmp/out"
    grep -q D001 "$file"
done
node -e '
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    require("node:assert")(doc.version === "2.1.0" &&
        doc.runs[0].results.some(r => r.ruleId === "D001"));
' <"$tmp/report file.sarif"
cp "$tmp/report file.html" "$tmp/original.html"
expect 2 report "$app" --fail-on never --format json -o "$tmp/report file.html"
cmp "$tmp/original.html" "$tmp/report file.html"
for src in main package dead; do
    cmp "tests/$src.txt" "$app/$src.blood"
done

# Opt-in findings stay out of the default report; stats retains M002/M003.
optin="$tmp/opt in"
mkdir "$optin"
cp tests/package.txt "$optin/package.blood"
{
    printf '%s\n' 'namespace fixture' '// TODO: remove' 'pub fn main() {}'
    for _ in $(seq 1 510); do printf '%s\n' '// padding'; done
} >"$optin/main.blood"
expect 0 check "$optin" --format json --fail-on never
json
expect 1 check "$optin" --select M002,M008 --format json --fail-on info
json M002 M008
# Focused family commands request their family's opt-in rules.
expect 1 smells "$optin" --format json --fail-on info
json M002 M008
printf '%s\n' '{"rules":{"M008":"warning"}}' >"$tmp/optin.json"
expect 1 check "$optin" --config "$tmp/optin.json" --format json --fail-on info
json M008
expect 0 stats "$optin" --format json
node -e '
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    const rules = doc.findings.map(f => f.rule);
    require("node:assert")(rules.includes("M002") && rules.includes("M003"));
    require("node:assert")(!rules.includes("M008") && !rules.includes("M006"));
' <"$tmp/out"

# Focused hotspots requests H004; stats can retain the same churn measurement.
churn="$tmp/churn"
mkdir "$churn"
cp tests/package.txt "$churn/package.blood"
printf '%s\n' 'namespace fixture' 'pub fn main() {}' >"$churn/main.blood"
git -C "$churn" init -q
git -C "$churn" config user.name Fixture
git -C "$churn" config user.email fixture@example.invalid
git -C "$churn" add .
git -C "$churn" commit -qm base
# A below-limit churn count is still a stats measurement.
expect 0 stats "$churn" --select H004 --format json
json H004
node -e '
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    const f = doc.findings.find(f => f.rule === "H004");
    require("node:assert")(f && f.actual === 1 && f.limit === 10);
' <"$tmp/out"
for i in $(seq 1 11); do
    printf '// touch %s\n' "$i" >>"$churn/main.blood"
    git -C "$churn" add main.blood
    git -C "$churn" commit -qm "touch $i"
done
expect 1 hotspots "$churn" --format json --fail-on warning
json H004
expect 0 stats "$churn" --select H004 --format json
json H004
expect 0 check "$churn" --format json --fail-on never
json


# review --staged reads the index and staged policy even when the worktree
# is broken. It must leave HEAD, the index and worktree bytes alone.
staged="$tmp/staged project"
mkdir "$staged"
git -C "$staged" init -q
git -C "$staged" config user.name Fixture
git -C "$staged" config user.email fixture@example.invalid
cp tests/package.txt "$staged/package.blood"
cp tests/advanced/before.txt "$staged/main.blood"
cp tests/advanced/stable.txt "$staged/stable.blood"
cp tests/advanced/tested_tests.txt "$staged/tested_tests.blood"
git -C "$staged" add .
git -C "$staged" commit -qm base
cp tests/advanced/after.txt "$staged/main.blood"
git -C "$staged" add main.blood
cp tests/broken.txt "$staged/main.blood"
head_before=$(git -C "$staged" rev-parse HEAD)
index_before=$(git -C "$staged" --no-optional-locks ls-files --stage -z | git hash-object --stdin)
expect 1 review "$staged" --staged --format json
json H001 H002 H003 H008
expect 2 review "$staged" --format json
test "$head_before" = "$(git -C "$staged" rev-parse HEAD)"
test "$index_before" = "$(git -C "$staged" --no-optional-locks ls-files --stage -z | git hash-object --stdin)"
cmp tests/broken.txt "$staged/main.blood"

# Staged policy wins over a different valid worktree policy and over broken
# unstaged configuration. Explicit --config remains a filesystem override.
printf '%s\n' '{"rules":{"H001":"off"}}' >"$staged/urubu.json"
git -C "$staged" add urubu.json
printf '%s\n' '{"rules":{"H001":"off","H002":"off","H003":"off"}}' >"$staged/urubu.json"
index_before=$(git -C "$staged" --no-optional-locks ls-files --stage -z | git hash-object --stdin)
expect 1 review "$staged" --staged --format json
json H002 H003 H008 H015
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    const f = doc.findings.find(f => f.rule === "H015");
    assert(f && f.path === "urubu.json" && f.symbol === "H001");
' <"$tmp/out"
printf '{\n' >"$staged/urubu.json"
expect 1 review "$staged" --staged --format json
json H002 H003 H008 H015
test "$head_before" = "$(git -C "$staged" rev-parse HEAD)"
test "$index_before" = "$(git -C "$staged" --no-optional-locks ls-files --stage -z | git hash-object --stdin)"

# An alternate index (as used by Git hooks) is honored without touching the
# repository's real index.
alternate="$tmp/alternate.index"
cp "$staged/.git/index" "$alternate"
before_blob=$(git -C "$staged" hash-object -w "$PWD/tests/advanced/before.txt")
GIT_INDEX_FILE="$alternate" git -C "$staged" update-index --cacheinfo "100644,$before_blob,main.blood"
GIT_INDEX_FILE="$alternate" git -C "$staged" update-index --force-remove urubu.json
real_index=$(git -C "$staged" --no-optional-locks ls-files --stage -z | git hash-object --stdin)
export GIT_INDEX_FILE="$alternate"
expect 0 review "$staged" --staged --format json
json
unset GIT_INDEX_FILE
test "$real_index" = "$(git -C "$staged" --no-optional-locks ls-files --stage -z | git hash-object --stdin)"

# Unsupported index entries are analysis errors, never a clean scan.
ln -s main.blood "$staged/link.blood"
git -C "$staged" add link.blood
expect 2 review "$staged" --staged --format json
grep -q 'unsupported staged Git entry' "$tmp/err"
git -C "$staged" rm -q --cached link.blood
rm "$staged/link.blood"

conflict="$tmp/staged-conflict"
mkdir "$conflict"
git -C "$conflict" init -q
git -C "$conflict" config user.name Fixture
git -C "$conflict" config user.email fixture@example.invalid
cp tests/package.txt "$conflict/package.blood"
cp tests/main.txt "$conflict/main.blood"
git -C "$conflict" add .
git -C "$conflict" commit -qm base
oid=$(git -C "$conflict" rev-parse HEAD:main.blood)
printf '100644 %s 1\tconflict.blood\n100644 %s 2\tconflict.blood\n' "$oid" "$oid" \
    | git -C "$conflict" update-index --index-info
conflict_index=$(git -C "$conflict" --no-optional-locks ls-files --stage -z | git hash-object --stdin)
expect 2 review "$conflict" --staged --format json
grep -q 'unmerged Git index entry' "$tmp/err"
test "$conflict_index" = "$(git -C "$conflict" --no-optional-locks ls-files --stage -z | git hash-object --stdin)"
# review --save and verify use one pinned base and fail closed on drift.
verify="$tmp/verify project"
mkdir "$verify"
git -C "$verify" init -q
git -C "$verify" config user.name Fixture
git -C "$verify" config user.email fixture@example.invalid
cp tests/package.txt "$verify/package.blood"
cp tests/advanced/before.txt "$verify/main.blood"
cp tests/advanced/stable.txt "$verify/stable.blood"
git -C "$verify" add .
git -C "$verify" commit -qm base
verify_base=$(git -C "$verify" rev-parse HEAD)
cp tests/advanced/after.txt "$verify/main.blood"
expect 1 review "$verify" --base "$verify_base" --select H001 --save "$tmp/review.json" --format json
json H001
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(process.argv[1], "utf8"));
    assert.equal(doc.schema_version, 2);
    assert.equal(doc.kind, "urubu.review");
    assert.equal(doc.findings.length, 1);
    assert.equal(doc.findings[0].rule, "H001");
    assert.ok(doc.base_cache);
    assert.equal(doc.base_cache.tree, doc.base.tree);
    assert.ok(doc.base_cache.blood_version.startsWith("blood "));
    assert.ok(Array.isArray(doc.base_cache.definitions) && doc.base_cache.definitions.length > 0);
    assert.ok(Array.isArray(doc.base_cache.findings) && doc.base_cache.findings.length > 0);
' "$tmp/review.json"
expect 1 verify "$tmp/review.json" --format json
cp "$tmp/out" "$tmp/verify-fast.json"
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.schema_version, 1);
    assert.equal(doc.kind, "urubu.verify");
    assert.equal(doc.gate_reached, true);
    assert.deepEqual(doc.counts, { resolved: 0, improved: 0, unchanged: 1, introduced: 0, worsened: 0 });
' <"$tmp/verify-fast.json"
# Mismatched blood_version falls back cleanly with byte-for-byte identical output.
node -e '
    const fs = require("node:fs");
    const doc = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
    doc.base_cache.blood_version = "blood 0.0.25 (old)";
    fs.writeFileSync(process.argv[2], JSON.stringify(doc) + "\n");
' "$tmp/review.json" "$tmp/review-old-ver.json"
expect 1 verify "$tmp/review-old-ver.json" --format json
cmp "$tmp/verify-fast.json" "$tmp/out"
# Legacy schema_version 1 snapshot without base_cache stays compatible and identical.
node -e '
    const fs = require("node:fs");
    const doc = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
    doc.schema_version = 1;
    delete doc.base_cache;
    fs.writeFileSync(process.argv[2], JSON.stringify(doc) + "\n");
' "$tmp/review.json" "$tmp/review-v1.json"
expect 1 verify "$tmp/review-v1.json" --format json
cmp "$tmp/verify-fast.json" "$tmp/out"
# Tampered base_cache.tree fails closed with exit 2 and empty stdout.
node -e '
    const fs = require("node:fs");
    const doc = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
    doc.base_cache.tree = "0123456789012345678901234567890123456789";
    fs.writeFileSync(process.argv[2], JSON.stringify(doc) + "\n");
' "$tmp/review.json" "$tmp/review-tampered.json"
expect 2 verify "$tmp/review-tampered.json" --format json
test ! -s "$tmp/out"
grep -q 'base_cache' "$tmp/err"
# Wiped base_cache definitions/findings fail closed instead of hiding H001.
node -e '
    const fs = require("node:fs");
    const doc = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
    doc.base_cache.definitions = [];
    doc.base_cache.findings = [];
    fs.writeFileSync(process.argv[2], JSON.stringify(doc) + "\n");
' "$tmp/review.json" "$tmp/review-wiped.json"
expect 2 verify "$tmp/review-wiped.json" --format json
test ! -s "$tmp/out"
grep -q 'no definitions' "$tmp/err"
cp tests/advanced/before.txt "$verify/main.blood"
expect 0 verify "$tmp/review.json" --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.gate_reached, false);
    assert.deepEqual(doc.counts, { resolved: 1, improved: 0, unchanged: 0, introduced: 0, worsened: 0 });
' <"$tmp/out"
cp tests/advanced/after.txt "$verify/main.blood"
printf 'namespace fixture\n' >"$verify/extra.blood"
expect 2 verify "$tmp/review.json" --format json
grep -q 'coverage changed' "$tmp/err"
rm "$verify/extra.blood"
printf '%s\n' '{"rules":{}}' >"$verify/urubu.json"
expect 2 verify "$tmp/review.json" --format json
grep -q 'configuration changed' "$tmp/err"
rm "$verify/urubu.json"
expect 2 review "$verify" --base "$verify_base" --select H001 --save "$tmp/review.json" --format json
printf '{\n' >"$tmp/bad-review.json"
expect 2 verify "$tmp/bad-review.json"
expect 2 review "$verify" --staged --save "$tmp/staged-review.json"

# --read-only-store accepts a checked store and fails closed on stale checkouts.
ro="$tmp/ro project"
mkdir "$ro"
cp tests/package.txt "$ro/package.blood"
cp tests/main.txt "$ro/main.blood"
(cd "$ro" && blood check >/dev/null 2>&1)
expect 0 check "$ro" --read-only-store --format json
expect 0 check "$ro" --read-only-store --format json-v2
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.coverage.read_only_store, true);
    assert(doc.coverage.notes.includes("read-only Blood store"));
' <"$tmp/out"
printf '\npub fn added() -> i64 { 1 }\n' >>"$ro/main.blood"
expect 2 check "$ro" --read-only-store --format json
grep -q 'refused --read-only-store' "$tmp/err"
expect 2 review "$verify" --staged --read-only-store

echo "Urubu integration checks passed"
