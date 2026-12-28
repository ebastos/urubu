import assert from "node:assert/strict";
import test from "node:test";
import { locationMatches, matches, parseReport } from "./adapter.mjs";
import { allCases } from "./cases.mjs";
import { aggregate, scoreCase } from "./metrics.mjs";

const finding = (rule, symbol, path, line = 0, extra = {}) => ({
    rule, symbol, path, line, column: 0, severity: "warning",
    message: `${rule} diagnostic for ${symbol}`, actual: 0, limit: 0, ...extra,
});

const report = (findings, extra = {}) => JSON.stringify({
    schema_version: 1, count: findings.length, findings, ...extra,
});

test("catalogue has exactly 50 unique cases", () => {
    assert.equal(allCases.length, 50);
    assert.equal(new Set(allCases.map((testCase) => testCase.id)).size, 50);
    for (const testCase of allCases) {
        assert.ok((testCase.rules?.length ?? 0) + (testCase.expected?.length ?? 0) > 0, testCase.id);
    }
});

test("parses only strict flat schema v1", () => {
    const parsed = parseReport(report([finding("H001", "demo.f", "a.blood", 3)]));
    assert.equal(parsed.version, 1);
    assert.equal(parsed.findings[0].symbol, "demo.f");
    assert.throws(() => parseReport(""), /invalid report JSON/);
    assert.throws(() => parseReport("[]"), /not a JSON object/);
    assert.throws(() => parseReport('{"schema_version":2,"findings":[]}'), /schema v1/);
    assert.throws(() => parseReport('{"schema_version":1,"count":0}'), /findings array/);
    assert.throws(() => parseReport(report([], { count: 1 })), /count/);
    assert.throws(() => parseReport(report([{ rule: "H001" }])), /path/);
    assert.throws(() => parseReport(report([finding("H01", "x", "a")])), /invalid rule/);
});

test("matches exact rule, symbol, path and context", () => {
    const item = finding("H015", "C001 fn:work", "a.blood", 3, { message: "New inline suppression" });
    assert.equal(matches(item, { rule: "H015", symbol: "C001 fn:work", path: "a.blood" }), true);
    assert.equal(matches(item, { rule: "H015", symbol: "C001 fn:other", path: "a.blood" }), false);
    assert.equal(matches(item, { rule: "H015", symbolAny: ["C001 fn:work"], messageHas: "suppression" }), true);
    assert.equal(matches(item, { rule: "H015", symbol: "C001 fn:work", messageHas: "missing" }), false);
    assert.equal(locationMatches(item, { line: 3, column: 0 }), true);
    assert.equal(locationMatches(item, { line: 4 }), false);
    assert.equal(locationMatches(item, { line: 4, location: false }), true);
});

test("scores multiset exactness, neutral cases and locations", () => {
    const testCase = {
        id: "case", group: "g",
        expected: [
            { rule: "H001", symbol: "a", path: "a.blood", line: 2 },
            { rule: "H003", symbol: "b", path: "b.blood", line: 4 },
        ],
    };
    const findings = [
        finding("H001", "a", "a.blood", 2),
        finding("H001", "a", "a.blood", 2),
        finding("H003", "wrong", "b.blood", 4),
    ];
    const score = scoreCase(testCase, findings);
    assert.deepEqual([score.tp, score.fp, score.fn, score.pass], [1, 2, 1, false]);
    assert.deepEqual([score.locationChecks, score.locationOk], [1, 1]);
    assert.equal(score.perRule.H003.fn, 1);

    const neutral = scoreCase({ id: "neutral", group: "g", expected: [], rules: ["H003"] },
        [finding("H003", "b", "b.blood", 4)]);
    assert.equal(neutral.neutral, true);
    assert.equal(neutral.fp, 1);
});

test("aggregate reports precision, recall and neutral false positives", () => {
    const results = [
        scoreCase({ id: "a", group: "g", expected: [{ rule: "H001", symbol: "a" }] },
            [finding("H001", "a", "a")]),
        scoreCase({ id: "b", group: "g", expected: [{ rule: "H002", symbol: "b" }], rules: ["H002"] }, []),
        scoreCase({ id: "c", group: "g", expected: [], rules: ["H003"] },
            [finding("H003", "c", "c")]),
    ];
    const { totals, perRule } = aggregate(results);
    assert.deepEqual([totals.tp, totals.fp, totals.fn], [1, 1, 1]);
    assert.equal(totals.precision, 0.5);
    assert.equal(totals.recall, 0.5);
    assert.equal(totals.neutralFalsePositives, 1);
    assert.equal(perRule.H002.fn, 1);
    assert.equal(perRule.H003.fp, 1);
});