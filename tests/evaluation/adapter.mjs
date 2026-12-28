// Strict Urubu JSON v1 adapter: review output must be a flat findings array.

const RULE = /^[A-Z]\d{3}$/;
const isObject = (value) => value !== null && typeof value === "object" && !Array.isArray(value);
const integer = (value) => Number.isInteger(value) && value >= 0;

function finding(value) {
    if (!isObject(value)) throw new Error("finding is not an object");
    for (const key of ["rule", "path", "symbol", "message", "severity"]) {
        if (typeof value[key] !== "string") throw new Error(`finding ${key} is not a string`);
    }
    for (const key of ["line", "column", "actual", "limit"]) {
        if (!integer(value[key])) throw new Error(`finding ${key} is not a nonnegative integer`);
    }
    if (!RULE.test(value.rule)) throw new Error(`invalid rule: ${value.rule || "(missing)"}`);
    return { rule: value.rule, path: value.path, line: value.line, column: value.column,
        symbol: value.symbol, message: value.message, severity: value.severity,
        actual: value.actual, limit: value.limit };
}

export function parseReport(stdout) {
    let document;
    try {
        document = JSON.parse(stdout);
    } catch (error) {
        throw new Error(`invalid report JSON: ${error.message}`);
    }
    if (!isObject(document)) throw new Error("report is not a JSON object");
    if (document.schema_version !== 1) {
        throw new Error(`expected schema v1, got ${JSON.stringify(document.schema_version)}`);
    }
    if (!Array.isArray(document.findings)) throw new Error("JSON v1 report has no findings array");
    if (document.count !== document.findings.length) throw new Error("JSON v1 count does not match findings");
    return { version: 1, findings: document.findings.map(finding) };
}

// Exact rule+symbol identity, with optional path/message context for
// path-level rules. Never match terminal text or fuzzy names.
export function matches(finding, expectation) {
    if (finding.rule !== expectation.rule) return false;
    const symbols = expectation.symbolAny ?? (expectation.symbol === undefined ? [] : [expectation.symbol]);
    if (symbols.length > 0 && !symbols.includes(finding.symbol)) return false;
    if (expectation.path !== undefined && finding.path !== expectation.path) return false;
    if (expectation.messageHas) {
        const needles = Array.isArray(expectation.messageHas) ? expectation.messageHas : [expectation.messageHas];
        const haystack = `${finding.symbol}\n${finding.message}`.toLowerCase();
        if (!needles.every((needle) => haystack.includes(needle.toLowerCase()))) return false;
    }
    if (expectation.measured && finding.actual === 0 && finding.limit === 0) return false;
    return true;
}

export function locationMatches(finding, expectation) {
    if (expectation.location === false) return true;
    if (!finding.path) return false;
    if (expectation.line !== undefined) {
        if (expectation.line === "positive" ? finding.line <= 0 : finding.line !== expectation.line) return false;
    }
    if (expectation.column !== undefined) {
        if (expectation.column === "positive" ? finding.column <= 0 : finding.column !== expectation.column) return false;
    }
    return true;
}