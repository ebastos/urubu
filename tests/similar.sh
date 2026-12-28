#!/usr/bin/env bash
# Disposable end-to-end checks for `urubu similar`.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/urubu-similar.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
app="$tmp/project with spaces"
mkdir -p "$app"
blood build -o "$tmp/urubu"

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

python3 - "$app" <<'PY'
from pathlib import Path
import sys
app = Path(sys.argv[1])
(app / "package.blood").write_text('''Package {
    name: "simfixture"
    src: "."
    entry: "simfixture.main"
}
''')
body = "\n".join(f"    x = x + {i}" for i in range(20))
(app / "main.blood").write_text(f'''namespace simfixture
pub fn main() {{ alpha() }}
pub fn alpha() {{
    let x: i64 = 0
{body}
}}
pub fn beta() {{
    let x: i64 = 0
{body}
}}
''')
(app / "other.blood").write_text(f'''namespace simfixture
pub fn delta() {{
    let x: i64 = 0
{body}
}}
''')
PY

expect 0 similar alpha "$app" --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.schema_version, 1);
    assert.equal(doc.count, doc.matches.length);
    assert(!("findings" in doc));
    assert(doc.matches.some(m => m.kind === "exact" &&
        m.left.path === "main.blood" && m.left.symbol === "alpha" &&
        m.right.path === "other.blood" && m.right.symbol === "delta" &&
        m.evidence.includes("identical") && m.matched_tokens >= 50 &&
        !("path" in m) && !("other_path" in m) && !("rule" in m)));
' <"$tmp/out"

expect 0 similar simfixture.alpha "$app" --format json
expect 2 similar missing-symbol "$app" --format json
grep -q "unknown symbol" "$tmp/err"

mkdir -p "$app/sub"
cat >"$app/sub/ambiguous.blood" <<'EOF'
namespace simfixture.sub
pub fn alpha() {
    let z: i64 = 1
    if z > 0 { return }
}
EOF
expect 2 similar alpha "$app" --format json
grep -q "ambiguous symbol" "$tmp/err"
rm -rf "$app/sub"

expect 2 similar alpha "$app" --format sarif
expect 2 similar alpha "$app" --limit 1001
expect 2 similar --changed-since 'HEAD..main' "$app" --format json

# Change mode: tracked modifications, untracked nonignored files, and limits.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
git -C "$app" init -q
git -C "$app" config user.name Fixture
git -C "$app" config user.email fixture@example.invalid
git -C "$app" add package.blood main.blood other.blood
git -C "$app" commit -qm base
cp "$app/other.blood" "$tmp/other.before"
python3 - "$app" <<'PY'
from pathlib import Path
import sys
app = Path(sys.argv[1])
body = "\n".join(f"    x = x + {i}" for i in range(20))
with (app / "other.blood").open("a") as f:
    f.write(f'''pub fn delta2() {{
    let x: i64 = 0
{body}
}}
''')
(app / "untracked.blood").write_text(f'''namespace simfixture
pub fn untracked_clone() {{
    let x: i64 = 0
{body}
}}
''')
(app / ".gitignore").write_text("ignored.blood\n")
(app / "ignored.blood").write_text(f'''namespace simfixture
pub fn ignored_clone() {{
    let x: i64 = 0
{body}
}}
''')
PY
expect 0 similar --changed-since HEAD "$app" --format json
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    const paths = new Set(doc.matches.flatMap(m => [m.left.path, m.right.path]));
    assert(paths.has("other.blood"));
    assert(paths.has("untracked.blood"));
    assert(doc.matches.some(m => m.left.symbol === "untracked_clone" || m.right.symbol === "untracked_clone"));
    // Ignored files may still be match partners, but are never change targets.
    assert(!doc.matches.some(m => m.left.symbol === "ignored_clone"));
    assert.equal(doc.truncated, false);
' <"$tmp/out"

expect 0 similar --changed-since HEAD "$app" --format json --limit 1
node -e '
    const assert = require("node:assert/strict");
    const doc = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    assert.equal(doc.count, 1);
    assert.equal(doc.truncated, true);
    assert.equal(doc.limit, 1);
' <"$tmp/out"

expect 2 similar --changed-since missing-ref "$app" --format json
grep -q "git rev-parse failed" "$tmp/err"

# Compiler failures stay off stdout and are never a clean result.
cp "$app/main.blood" "$tmp/main.before"
printf 'namespace simfixture\npub fn broken( {\n' >"$app/broken.blood"
expect 2 similar alpha "$app" --format json
grep -q "blood" "$tmp/err"
rm "$app/broken.blood"
cmp "$tmp/main.before" "$app/main.blood"
cmp "$tmp/other.before" <(git -C "$app" show HEAD:other.blood)

echo "Urubu similar integration checks passed"