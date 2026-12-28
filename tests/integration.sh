#!/usr/bin/env bash
# Run from any directory with Blood 0.0.25, Git and Node on PATH.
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

echo "Urubu integration checks passed"
