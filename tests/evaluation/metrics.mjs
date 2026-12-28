import { locationMatches, matches } from "./adapter.mjs";

const rate = (a, b) => (b === 0 ? null : a / b);
const emptyMetric = () => ({ expected: 0, tp: 0, fp: 0, fn: 0 });

// Maximum bipartite matching keeps duplicate expectations and diagnostics exact.
function pair(expectations, findings) {
    const match = new Array(expectations.length).fill(-1);
    const owner = new Array(findings.length).fill(-1);
    function augment(index, seen) {
        for (let i = 0; i < findings.length; i++) {
            if (seen[i] || !matches(findings[i], expectations[index])) continue;
            seen[i] = true;
            if (owner[i] === -1 || augment(owner[i], seen)) {
                owner[i] = index;
                match[index] = i;
                return true;
            }
        }
        return false;
    }
    for (let i = 0; i < expectations.length; i++) augment(i, []);
    return { match, owner };
}

export function scoreCase(testCase, findings) {
    const expectations = testCase.expected ?? [];
    const { match, owner } = pair(expectations, findings);
    const perRule = {};
    const rule = (id) => (perRule[id] ??= emptyMetric());
    const missing = [];
    let locationChecks = 0;
    let locationOk = 0;
    for (let i = 0; i < expectations.length; i++) {
        const expectation = expectations[i];
        rule(expectation.rule).expected++;
        const index = match[i];
        if (index < 0) {
            missing.push(expectation);
            rule(expectation.rule).fn++;
            continue;
        }
        rule(expectation.rule).tp++;
        if (expectation.location !== false) {
            locationChecks++;
            if (locationMatches(findings[index], expectation)) locationOk++;
        }
    }
    const unexpected = [];
    for (let i = 0; i < findings.length; i++) {
        if (owner[i] !== -1) continue;
        unexpected.push(findings[i]);
        rule(findings[i].rule).fp++;
    }
    for (const metric of Object.values(perRule)) {
        metric.precision = rate(metric.tp, metric.tp + metric.fp);
        metric.recall = rate(metric.tp, metric.tp + metric.fn);
    }
    return {
        id: testCase.id, group: testCase.group, neutral: expectations.length === 0,
        expected: expectations.length, tp: match.filter((index) => index >= 0).length,
        fp: unexpected.length, fn: missing.length, locationChecks, locationOk,
        pass: missing.length === 0 && unexpected.length === 0,
        missing, unexpected, perRule,
    };
}

export function aggregate(results) {
    const totals = {
        cases: results.length, evaluated: results.length, expected: 0, tp: 0, fp: 0, fn: 0,
        neutralCases: 0, neutralFalsePositives: 0, locationChecks: 0, locationOk: 0,
    };
    const perRule = {};
    const failures = [];
    const unexpected = [];
    for (const result of results) {
        for (const key of ["expected", "tp", "fp", "fn", "locationChecks", "locationOk"]) {
            totals[key] += result[key];
        }
        if (result.neutral) {
            totals.neutralCases++;
            if (result.fp > 0) totals.neutralFalsePositives++;
        }
        for (const [id, metric] of Object.entries(result.perRule)) {
            const target = perRule[id] ??= emptyMetric();
            for (const key of ["expected", "tp", "fp", "fn"]) target[key] += metric[key];
        }
        for (const expectation of result.missing) failures.push({ case: result.id, expectation });
        for (const finding of result.unexpected) {
            unexpected.push({ case: result.id, rule: finding.rule, symbol: finding.symbol,
                path: finding.path, line: finding.line });
        }
    }
    totals.precision = rate(totals.tp, totals.tp + totals.fp);
    totals.recall = rate(totals.tp, totals.tp + totals.fn);
    totals.locationRate = rate(totals.locationOk, totals.locationChecks);
    for (const metric of Object.values(perRule)) {
        metric.precision = rate(metric.tp, metric.tp + metric.fp);
        metric.recall = rate(metric.tp, metric.tp + metric.fn);
    }
    return { totals, perRule, failures, unexpected };
}