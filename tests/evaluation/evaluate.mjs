#!/usr/bin/env node
// Developer evaluation for Urubu review. Builds disposable Git Blood packages
// and invokes only: urubu review --base HEAD --select ... --format json.

import { spawnSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { parseReport } from "./adapter.mjs";
import { allCases, groups } from "./cases.mjs";
import { aggregate, scoreCase } from "./metrics.mjs";

const ROOT = fileURLToPath(new URL("../..", import.meta.url));
const CASE_COUNT = 50;
const GIT_ENV = ["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_OBJECT_DIRECTORY", "GIT_COMMON_DIR"];
const USAGE = `Usage: node tests/evaluation/evaluate.mjs [options]

  --urubu PATH       Use an existing binary instead of building this checkout
  --group NAME       Run one group (repeatable; default: all ${CASE_COUNT} cases)
  --json FILE        Write the full report as JSON (use - for stdout only)
  --keep             Keep disposable packages and print their location
  --list             List groups and cases without running
  --help             Show this help

Exit: 0 evaluation passed, 1 expected/actual mismatch, 2 harness/analysis error.
`;

function fail(message) {
    throw new Error(message);
}

function parseArgs(argv) {
    const options = { urubu: "", groups: [], json: "", keep: false, list: false, help: false };
    for (let i = 0; i < argv.length; i++) {
        const arg = argv[i];
        const value = () => {
            if (i + 1 >= argv.length) fail(`missing value for ${arg}`);
            return argv[++i];
        };
        if (arg === "--urubu") options.urubu = value();
        else if (arg === "--group") options.groups.push(value());
        else if (arg === "--json") options.json = value();
        else if (arg === "--keep") options.keep = true;
        else if (arg === "--list") options.list = true;
        else if (arg === "--help" || arg === "-h") options.help = true;
        else if (arg.startsWith("--urubu=")) options.urubu = arg.slice(8);
        else if (arg.startsWith("--group=")) options.groups.push(arg.slice(8));
        else if (arg.startsWith("--json=")) options.json = arg.slice(7);
        else fail(`unknown option: ${arg}`);
    }
    return options;
}

function environment() {
    const env = { ...process.env, GIT_CONFIG_NOSYSTEM: "1" };
    for (const name of GIT_ENV) delete env[name];
    return env;
}

function run(command, cwd, allowFailure = false) {
    const result = spawnSync(command[0], command.slice(1), {
        cwd,
        env: environment(),
        encoding: "utf8",
        maxBuffer: 64 * 1024 * 1024,
    });
    if (result.error) throw result.error;
    if (!allowFailure && result.status !== 0) {
        throw new Error(`${command.join(" ")} exited ${result.status}\n${result.stdout}\n${result.stderr}`);
    }
    return result;
}

function git(dir, ...args) {
    run(["git", ...args], dir);
}

function writeFiles(dir, files) {
    for (const [relative, content] of Object.entries(files)) {
        if (content === null || content === undefined) continue;
        if (path.isAbsolute(relative) || relative.split(/[\\/]/).includes("..")) {
            fail(`unsafe fixture path: ${relative}`);
        }
        const target = path.join(dir, relative);
        fs.mkdirSync(path.dirname(target), { recursive: true });
        fs.writeFileSync(target, content);
    }
}

function runNamespaces(files, mainPath) {
    const namespaces = new Set();
    for (const [relative, content] of Object.entries(files)) {
        if (relative === mainPath || typeof content !== "string") continue;
        const namespace = /namespace\s+([A-Za-z_][A-Za-z0-9_.]*)/.exec(content);
        if (namespace && /\bfn\s+run\s*\(/.test(content)) namespaces.add(namespace[1]);
    }
    return [...namespaces].sort();
}

function mainFile(namespace, calls, needsEnv) {
    const body = calls.map((name) => `        ${name}.run()\n`).join("");
    if (needsEnv) {
        return `namespace ${namespace}\n\npub fn main() needs { std.sys.Env } {\n    provide { std.sys.Host } {\n${body}    }\n}\n`;
    }
    return `namespace ${namespace}\n\npub fn main() {\n${body}}\n`;
}

function baseFiles(testCase) {
    const files = {};
    if (testCase.workspace) {
        files["workspace.blood"] = 'Workspace { members: ["app", "lib"] }\n';
        Object.assign(files, testCase.workspacePackages);
    } else {
        files["package.blood"] = testCase.package;
    }
    if (testCase.config) files["urubu.json"] = testCase.config;
    if (testCase.gitignore) files[".gitignore"] = testCase.gitignore;
    return { ...files, ...testCase.before };
}

function changedFiles(testCase, base) {
    const files = { ...base };
    if (testCase.afterPackage) files["package.blood"] = testCase.afterPackage;
    if (testCase.afterConfig) files["urubu.json"] = testCase.afterConfig;
    if (testCase.afterWorkspacePackages) Object.assign(files, testCase.afterWorkspacePackages);
    return { ...files, ...testCase.after };
}

function withMain(testCase, files) {
    const mainPath = testCase.workspace ? "app/main.blood" : "main.blood";
    const namespace = testCase.workspace ? "app" : "eval";
    const scanned = testCase.workspace
        ? Object.fromEntries(Object.entries(files).filter(([name]) => name.startsWith("app/"))) : files;
    return { ...files, [mainPath]: mainFile(namespace, runNamespaces(scanned, mainPath), testCase.mainNeedsEnv) };
}

function selectedRules(testCase) {
    const rules = [...(testCase.rules ?? []), ...(testCase.expected ?? []).map((item) => item.rule)];
    return [...new Set(rules)].sort();
}

function commandFor(binary, rules) {
    return [binary, "review", "--base", "HEAD", "--select", rules.join(","), "--format", "json"];
}

function executeCase(testCase, context) {
    const dir = path.join(context.tempRoot, `${context.index} ${testCase.group} ${testCase.id}`);
    fs.mkdirSync(dir, { recursive: true });
    const base = withMain(testCase, baseFiles(testCase));
    const after = withMain(testCase, changedFiles(testCase, base));
    writeFiles(dir, base);
    git(dir, "init", "-q");
    git(dir, "config", "user.name", "Urubu Evaluation");
    git(dir, "config", "user.email", "evaluation@example.invalid");
    git(dir, "add", "-A");
    git(dir, "commit", "-qm", `base ${testCase.id}`);
    writeFiles(dir, after);
    for (const relative of Object.keys(base)) {
        if (!(relative in after)) fs.rmSync(path.join(dir, relative), { force: true });
    }

    const rules = selectedRules(testCase);
    if (rules.length === 0) fail(`${testCase.id} has no selected rules`);
    const command = commandFor(context.binary, rules);
    const started = process.hrtime.bigint();
    const result = run(command, dir, true);
    const latencyMs = Number(process.hrtime.bigint() - started) / 1e6;
    let parsed;
    let analysisError = "";
    if (result.status !== 0 && result.status !== 1) {
        analysisError = `exit ${result.status}: ${(result.stderr || result.stdout).trim()}`;
    } else {
        try {
            parsed = parseReport(result.stdout);
            if (result.status === 1 && parsed.findings.length === 0) {
                analysisError = "exit 1 with an empty report";
            }
        } catch (error) {
            analysisError = error.message;
        }
    }
    const findings = parsed?.findings ?? [];
    return {
        testCase, dir, status: result.status, latencyMs,
        stdoutBytes: Buffer.byteLength(result.stdout),
        stderrBytes: Buffer.byteLength(result.stderr),
        schemaVersion: parsed?.version ?? null,
        findings: findings.length,
        analysisError,
        score: scoreCase(testCase, findings),
    };
}

function percentile(values, fraction) {
    if (values.length === 0) return 0;
    const sorted = [...values].sort((a, b) => a - b);
    return sorted[Math.min(sorted.length - 1, Math.floor(fraction * sorted.length))];
}

function cliChecks(binary, dir) {
    const checks = [];
    const record = (name, result) => {
        checks.push({ name, ok: result.status === 2 && result.stdout === "" && result.stderr.trim() !== "",
            status: result.status, stderr: result.stderr.trim().slice(0, 300) });
    };
    record("invalid revision", run([
        binary, "review", "--base", "HEAD~999", "--select", "H001", "--format", "json",
    ], dir, true));
    record("unknown rule", run([
        binary, "review", "--base", "HEAD", "--select", "H999", "--format", "json",
    ], dir, true));
    return checks;
}

const percent = (value) => (value === null ? "n/a" : `${(value * 100).toFixed(1)}%`);

function printSummary(binaryVersion, runs, report, checks, tempRoot, keep) {
    const { totals, perRule } = report;
    const latencies = runs.map((item) => item.latencyMs);
    const bytes = runs.reduce((sum, item) => sum + item.stdoutBytes, 0);
    const stderrBytes = runs.reduce((sum, item) => sum + item.stderrBytes, 0);
    const findings = runs.reduce((sum, item) => sum + item.findings, 0);
    const elapsed = latencies.reduce((sum, value) => sum + value, 0);
    console.log(`Urubu evaluation (${binaryVersion})`);
    console.log("Target: review --format json (schema v1, flat findings)");
    console.log(`Cases: ${totals.cases} run, ${totals.cases - report.analysisFailures} evaluated`);
    console.log(`Pairs: ${totals.expected} expected, TP ${totals.tp}, FP ${totals.fp}, FN ${totals.fn}`);
    console.log(`Precision ${percent(totals.precision)}, recall ${percent(totals.recall)}`);
    console.log(`Neutral cases: ${totals.neutralCases}, with false positives: ${totals.neutralFalsePositives}`);
    console.log(`Locations: ${totals.locationOk}/${totals.locationChecks} (${percent(totals.locationRate)})`);
    console.log(`Output: ${bytes} stdout bytes, ${stderrBytes} stderr bytes, ${findings} findings ` +
        `(${findings ? (bytes / findings).toFixed(1) : "0.0"}/finding)`);
    console.log(`Latency: ${(elapsed / 1000).toFixed(2)}s total, ` +
        `${(elapsed / Math.max(1, runs.length)).toFixed(1)}ms/case, ` +
        `p50 ${percentile(latencies, 0.5).toFixed(0)}ms, p95 ${percentile(latencies, 0.95).toFixed(0)}ms`);
    console.log("Per rule:");
    console.log("  rule   expected  TP  FP  FN  precision  recall");
    for (const id of Object.keys(perRule).sort()) {
        const metric = perRule[id];
        console.log(`  ${id}  ${String(metric.expected).padStart(8)}  ${String(metric.tp).padStart(2)}  ` +
            `${String(metric.fp).padStart(2)}  ${String(metric.fn).padStart(2)}  ` +
            `${percent(metric.precision).padStart(9)}  ${percent(metric.recall).padStart(6)}`);
    }
    for (const runResult of runs) {
        if (runResult.analysisError) {
            console.log(`Analysis failure [${runResult.testCase.id}]: ${runResult.analysisError}`);
        }
    }
    for (const failure of report.failures.slice(0, 20)) {
        console.log(`Missing [${failure.case}]: ${failure.expectation.rule} ` +
            `${failure.expectation.symbol ?? "(context)"}`);
    }
    for (const finding of report.unexpected.slice(0, 20)) {
        console.log(`Unexpected [${finding.case}]: ${finding.rule} ${finding.symbol} ` +
            `${finding.path}:${finding.line}`);
    }
    for (const check of checks) {
        if (!check.ok) console.log(`CLI check failed: ${check.name} (exit ${check.status}) ${check.stderr}`);
    }
    if (keep) console.log(`Fixtures kept at: ${tempRoot}`);
}

function list() {
    for (const group of groups) {
        console.log(`${group.name} (${group.cases.length}): ${group.description}`);
        for (const testCase of group.cases) {
            const expected = (testCase.expected ?? []).map((item) => item.rule).join(",") || "neutral";
            console.log(`  ${testCase.id} [${expected}]`);
        }
    }
    console.log(`${allCases.length} cases in ${groups.length} groups`);
}

async function main() {
    let options;
    try {
        options = parseArgs(process.argv.slice(2));
    } catch (error) {
        console.error(`evaluate: ${error.message}\n${USAGE}`);
        return 2;
    }
    if (options.help) { console.log(USAGE); return 0; }
    if (options.list) { list(); return 0; }
    if (allCases.length !== CASE_COUNT) {
        console.error(`evaluate: catalogue has ${allCases.length} cases, expected ${CASE_COUNT}`);
        return 2;
    }
    const selectedGroups = groups.filter((group) =>
        options.groups.length === 0 || options.groups.includes(group.name));
    if (selectedGroups.length === 0) {
        console.error(`evaluate: no groups match: ${options.groups.join(",")}`);
        return 2;
    }
    const names = new Set(selectedGroups.map((group) => group.name));
    const cases = allCases.filter((testCase) => names.has(testCase.group));
    const tempRoot = fs.mkdtempSync(path.join(os.tmpdir(), "urubu eval "));
    const keep = options.keep;
    try {
        let binary = options.urubu;
        if (!binary) {
            binary = path.join(tempRoot, "urubu");
            const build = run(["blood", "build", "-o", binary], ROOT, true);
            if (build.status !== 0) fail(`blood build failed:\n${build.stdout}\n${build.stderr}`);
        }
        binary = path.resolve(binary);
        const version = run([binary, "--version"], ROOT, true);
        const help = run([binary, "--help"], ROOT, true);
        if (version.status !== 0 || help.status !== 0
            || !/^\s*urubu review\b/m.test(help.stdout)) {
            fail("binary does not provide the strict review command (no fallback CLI)");
        }
        const context = { binary, tempRoot, index: 0 };
        const runs = [];
        for (const testCase of cases) {
            context.index++;
            runs.push(executeCase(testCase, context));
        }
        const report = aggregate(runs.map((runResult) => runResult.score));
        report.analysisFailures = runs.filter((runResult) => runResult.analysisError).length;
        const checks = runs.length > 0 ? cliChecks(binary, runs[0].dir) : [];
        const output = {
            binary: { path: binary, version: version.stdout.trim() },
            target: { command: "review", schemaVersion: 1, grouped: false },
            totals: report.totals,
            perRule: report.perRule,
            failures: report.failures,
            unexpected: report.unexpected,
            analysisFailures: report.analysisFailures,
            runs: runs.map((runResult) => ({
                case: runResult.testCase.id, group: runResult.testCase.group, status: runResult.status,
                schemaVersion: runResult.schemaVersion, latencyMs: runResult.latencyMs,
                stdoutBytes: runResult.stdoutBytes, stderrBytes: runResult.stderrBytes,
                findings: runResult.findings, analysisError: runResult.analysisError,
            })),
            cliChecks: checks,
        };
        if (options.json === "-") {
            console.log(JSON.stringify(output, null, 2));
        } else {
            if (options.json) fs.writeFileSync(options.json, `${JSON.stringify(output, null, 2)}\n`);
            printSummary(version.stdout.trim(), runs, report, checks, tempRoot, keep);
        }
        const analysisFailed = report.analysisFailures > 0;
        const evaluationFailed = report.totals.fn > 0 || report.totals.fp > 0
            || report.totals.neutralFalsePositives > 0 || checks.some((check) => !check.ok);
        if (analysisFailed) return 2;
        return evaluationFailed ? 1 : 0;
    } catch (error) {
        console.error(`evaluate: ${error.message}`);
        if (keep) console.error(`Fixtures kept at: ${tempRoot}`);
        return 2;
    } finally {
        if (!keep) fs.rmSync(tempRoot, { recursive: true, force: true });
    }
}

main().then((status) => { process.exitCode = status; }, (error) => {
    console.error(error);
    process.exitCode = 2;
});