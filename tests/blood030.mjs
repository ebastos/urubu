// Exercise real Git snapshots and compiler JSON. Only Urubu itself is built.
import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const root = mkdtempSync(join(tmpdir(), 'urubu-030-'));
const bin = join(root, 'urubu');
const write = (name, text) => writeFileSync(join(root, name), text);
const git = (...args) => execFileSync('git', args, { cwd: root, encoding: 'utf8' }).trim();
const env = { ...process.env, PATH: root + ':' + process.env.PATH };
function run(status, ...args) {
    const result = spawnSync(bin, args, { cwd: root, env, encoding: 'utf8' });
    assert.equal(result.status, status, args.join(' ') + '\n' + result.stderr + result.stdout);
    if (status === 2) {
        assert.equal(result.stdout, '');
        assert.ok(result.stderr.trim());
    } else return JSON.parse(result.stdout);
}
function findings(expected, ...args) {
    const doc = run(expected.length ? 1 : 0, ...args, '--fail-on', 'info', '--format', 'json');
    assert.equal(doc.count, doc.findings.length);
    assert.deepEqual(doc.findings.map(f => f.rule).sort(), expected);
    return doc.findings;
}
const pkg = 'Package { name: "demo", entry: "demo.main", src: ".", caps: [.Stdio], toolchain: "0.0.30", ffi: Ffi { symbols: ["getpid"] } }';
const source = `namespace demo
pub struct Event { pub x: u64 }
pub enum Mode { Read, Write }
pub trait Runner { fn run(r: Self) -> i64 }
pub service Greet { fn hello() -> i64 }
pub fn main() -> u8 { 0 }
`;
try {
    execFileSync('blood', ['build', '-o', bin], { stdio: 'inherit' });
    const real = execFileSync('which', ['blood'], { encoding: 'utf8' }).trim();
    const quote = s => "'" + s.replaceAll("'", "'\\''") + "'";
    const log = join(root, 'commands');
    writeFileSync(join(root, 'blood'), `#!/bin/sh
echo "$*" >> ${quote(log)}
case " $* " in *" --kind test "*) ;; *" build "*|*" run "*|*" test "*) exit 99;; esac
exec ${quote(real)} "$@"
`, { mode: 0o755 });
    git('init', '-q');
    write('main.blood', source);
    write('package.blood', pkg);
    write('blood-lint.json', '{"lexicon":true}');
    mkdirSync(join(root, '.github/workflows'), { recursive: true });
    write('.github/workflows/ci.yml', 'env:\n  BLOOD_VERSION: 0.0.30\n');
    git('add', 'main.blood', 'package.blood', 'blood-lint.json', '.github/workflows/ci.yml');
    const tree = git('write-tree');
    const base = git('-c','user.name=Fixture','-c','user.email=fixture@example.invalid','commit-tree',tree,'-m','fixture');
    git('update-ref','HEAD',base);
    const change = source.replace('x: u64', 'x: u64, pub notch: bool = false')
        .replace('Read, Write','Read, Write, Append').replaceAll('-> i64','-> u64')
        .replace('{ 0 }','{ provide { std.Unsafe, std.sys.Host } { 0 } }');
    write('main.blood', change);
    write('blood-lint.json','{"lexicon":false}');
    const expected = ['H019','H019','H020','H021','H023','H023'];
    const rows = findings(expected, 'review');
    assert.equal(rows.find(f => f.symbol === 'demo.Event').severity, 'info');
    findings(expected, 'review', '--save', join(root, 'before.json'));
    const verification = run(1, 'verify', join(root, 'before.json'), '--format', 'json');
    assert.equal(verification.gate_reached, true);
    git('add','main.blood','blood-lint.json');
    write('main.blood', source);
    findings(expected, 'review', '--staged');
    write('main.blood', change);
    write('urubu.json','{"architecture":{"provider_boundaries":[{"from":".","forbid_provide":["std.Unsafe"]}]}}');
    findings(['A009'], 'architecture', '--select', 'A009');
    findings(['H011'], 'review', '--select', 'H011');
    write('urubu.json','{"architecture":{"provider_boundaries":[]}}');
    findings([], 'architecture', '--select', 'A009');
    write('main.blood',change.replace('provide { std.Unsafe, std.sys.Host } { 0 }','provide { std.Unsafe } { provide { std.sys.Host } { 0 } }'));
    findings(['H020'], 'review', '--select', 'H020');
    write('main.blood', source.replace('{ 0 }','{ provide { std.sys.Host } { let _ = try std.sys.Stdio.write_out("ok"); 0 } }'));
    findings(['M010'], 'smells', '--select', 'M010', '--offline');
    write('main.blood',source);
    findings([], 'check','--offline','--select','M010');
    run(0,'impact','demo.main','--offline','--format','json');
    run(0,'similar','demo.main','--offline','--format','json');
    const calls = readFileSync(log, 'utf8');
    assert.match(calls, /--frozen map /);
    assert.match(calls, /--frozen lint --dead/);
    assert.doesNotMatch(calls, /\b(build|run|test)\b(?!\s+--all)/);
    findings([], 'review', '--select', 'H025');
    write('package.blood',pkg.replace('"getpid"', '"getpid","getuid"'));
    write('.blood-version','0.0.27\n');
    git('add','package.blood','.blood-version');
    findings(['H021','H022','H024'],'review','--select','H021,H022,H024');
    assert.equal(run(1, 'review', '--select','H021,H022,H024','--format','json-v2').coverage.compiler,false);
    findings(['H021','H022','H024','H025'],'review','--select','H021,H022,H024,H025');
    assert.equal(run(1, 'review', '--select','H021,H022,H024,H025','--format','json-v2').coverage.compiler,false);
    findings(['H022','H024'],'review','--staged','--select','H022,H024');
    findings(['H022','H024'],'diff','HEAD','--select','H022,H024');
    write('.blood-version','0.0.30\n');
    findings([], 'review','--select','H024');
    findings([], 'review','--select','H025');
    write('.github/workflows/ci.yml', 'env:\n  BLOOD_VERSION: 0.0.29\n');
    const drift = findings(['H025'], 'review','--select','H025');
    assert.equal(drift.length, 1);
    assert.equal(drift[0].path, '.github/workflows/ci.yml');
    assert.equal(drift[0].severity, 'warning');
    rmSync(join(root,'blood-lint.json'));
    findings(['H021'], 'review', '--select','H021');
    const grantPkg = pkg.replace('ffi: Ffi',
        'grants: [Grant { via: ["http", "leaf"], source: .Blood, caps: [.Fs] }], ffi: Ffi');
    write('package.blood', grantPkg);
    git('add', 'package.blood');
    const grantBase = git('-c','user.name=Fixture','-c','user.email=fixture@example.invalid',
        'commit-tree', git('write-tree'), '-m', 'grant fixture');
    write('package.blood', grantPkg.replace('"http", "leaf"', '"other", "leaf"'));
    const reroute = findings(['H018'], 'review', '--base', grantBase, '--select', 'H018');
    assert.equal(reroute.length, 1);
    assert.equal(reroute[0].symbol, 'leaf');
    assert.equal(reroute[0].path, 'package.blood');
    assert.ok(reroute[0].message.includes('via: other -> leaf'));
    const native = 'Package { name: "demo", entry: "demo.main", src: ".", ffi: Ffi { archives: [Archive { target: "macos-arm64", url: "https://example.invalid/archive", sha256: "' + 'a'.repeat(64) + '" }] } }';
    write('package.blood',native);
    git('add','package.blood');
    const nativeBase = git('-c','user.name=Fixture','-c','user.email=fixture@example.invalid','commit-tree',git('write-tree'),'-m','native fixture');
    write('package.blood',native.replace('a'.repeat(64),'b'.repeat(64)));
    const archive = findings(['H022'], 'review', '--base', nativeBase, '--select', 'H022');
    assert.equal(archive[0].symbol,'ffi.archives');
    assert.ok(!JSON.stringify(archive).includes('example.invalid'));
    write('blood-lint.json','{"allow":42}');
    run(2,'review','--select','H021','--format','json');
    write('package.blood','Package { name: "demo", ffi: Ffi { symbols: [ } }');
    run(2,'review','--select','H022','--format','json');
    assert.equal(readFileSync(log,'utf8'), calls);
    console.log('Blood 0.0.30 review checks passed');
} finally {
    rmSync(root, { recursive: true, force: true });
}
