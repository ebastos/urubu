// 50 real before/after cases. Each case runs in its own disposable Git package.

const src = (ns, ...decls) => `namespace ${ns}\n\n${decls.join("\n")}\n`;
const lineOf = (text, needle) => {
    const at = text.indexOf(needle);
    if (at < 0) throw new Error(`fixture text is missing: ${needle}`);
    return text.slice(0, at).split("\n").length;
};
// Salt changes literals/identifiers without changing the clone shape.
const cloneFn = (name, param = "x", local = "y", add = 3, salt = 0) => `fn ${name}(${param}: i64) -> i64 {\n    let ${local} = ${param} * ${2 + salt}\n    ${local} = ${local} + ${add}\n    ${local} = ${local} * ${param}\n    ${local} = ${local} - ${5 + salt}\n    ${local} = ${local} + ${param}\n    ${local} = ${local} * ${2 + salt}\n    ${local} = ${local} - ${param}\n    ${local} = ${local} + ${7 + salt}\n    ${local} = ${local} * ${3 + salt}\n    ${local} = ${local} + ${param}\n    ${local}\n}`;
const decisions = (name, count) => `fn ${name}(x: i64) -> i64 {\n${Array.from({ length: count }, (_, i) => `    if x == ${i + 1} { return ${(i + 1) * 2} }`).join("\n")}\n    x\n}`;
const runIf = (expression) => `fn run() {\n    if ${expression} { return }\n}`;
const runEmpty = () => "fn run() {}";
const cloneRun = (...names) => `fn run() {\n    if ${names.map((name) => `${name}(1)`).join(" + ")} > 0 { return }\n}`;
const pkg = (name, { caps, entry = "eval.main" } = {}) => `Package {\n    name: "${name}"\n    src: "."\n    entry: "${entry}"\n${caps ? `    caps: [${caps.map((cap) => `.${cap}`).join(", ")}]\n` : ""}}\n`;
const expectation = (rule, symbol, path, line, extra = {}) => ({ rule, symbol, path, line, ...extra });
const found = (rule, symbol, needle, extra = {}) => ({ after, path }) =>
    [expectation(rule, symbol, path, lineOf(after, needle), extra)];

function codeCase(id, namespace, before, after, expected, options = {}) {
    return {
        id,
        before: { [`${namespace}/code.blood`]: src(namespace, before), ...(options.beforeFiles ?? {}) },
        after: { [`${namespace}/code.blood`]: src(namespace, after), ...(options.afterFiles ?? {}) },
        expected: typeof expected === "function" ? expected({
            before: src(namespace, before), after: src(namespace, after), path: `${namespace}/code.blood`,
        }) : expected,
        rules: options.rules,
    };
}

const strictPolicy = '{"rules":{"C001":{"max":5,"severity":"error"},"C002":{"max":10,"severity":"warning"},"M008":"error"},"project":{"exclude":["generated/**"]},"architecture":{"boundaries":[{"from":"domain","forbid":["infra"]}]}}\n';
const relaxedPolicy = '{"rules":{"C001":{"max":10,"severity":"warning"},"C002":"off","M008":"info"},"project":{"exclude":["generated/**","legacy/**"]},"architecture":{"boundaries":[]}}\n';
const boundaryPolicy = '{"architecture":{"boundaries":[{"from":"domain","forbid":["infra"]},{"from":"domain2","forbid":["infra"]}]}}\n';
const generatedOnly = '{"project":{"exclude":["generated/**"]}}\n';
const legacyExcluded = '{"project":{"exclude":["generated/**","legacy/**"]}}\n';

function cycleFiles(a, b, { pingCalls = false, pongCalls = false, pongArg = "x - 1", comment = "" } = {}) {
    return {
        [`${a}/one.blood`]: src(a, `${comment}fn ping(x: i64) -> i64 { if x <= 0 { 0 } else { ${pingCalls ? `${b}.pong(x - 1)` : "x"} } }`, runIf("ping(2) > 0")),
        [`${b}/two.blood`]: src(b, `fn pong(x: i64) -> i64 { ${pongCalls ? `${a}.ping(${pongArg})` : "x"} }`, runIf("pong(2) > 0")),
    };
}
const cycleCase = (id, a, b, before, after, expected = [], rules = ["H011"]) =>
    ({ id, before: cycleFiles(a, b, before), after: cycleFiles(a, b, after), expected, rules });

export const groups = [
    {
        name: "core", description: "H001/H002/H003 positive, negative and boundary changes.",
        package: pkg("eval_core"),
        cases: [
            codeCase("h001-decisions", "c01", `fn decisions(x: i64) -> i64 { x }\n\n${runIf("decisions(1) > 0")}`, `${decisions("decisions", 4)}\n\n${runIf("decisions(1) > 0")}`, found("H001", "c01.decisions", "fn decisions", { actual: 4, limit: 3, messageHas: "complexity" })),
            codeCase("h001-plus-three-is-boundary", "c02", `fn decisions(x: i64) -> i64 { x }\n\n${runIf("decisions(1) > 0")}`, `${decisions("decisions", 3)}\n\n${runIf("decisions(1) > 0")}`, [], { rules: ["H001"] }),
            codeCase("h002-exact-clone", "c03", `${cloneFn("original", "x", "y", 3, 1)}\n\n${cloneRun("original")}`, `${cloneFn("original", "x", "y", 3, 1)}\n\n${cloneFn("duplicate", "x", "y", 3, 1)}\n\n${cloneRun("original", "duplicate")}`, found("H002", "duplicate", "fn duplicate", { column: 1, actual: 1, limit: 0, messageHas: "redundant" })),
            (() => { const moved = cloneFn("original", "x", "y", 3, 2); return {
                id: "h002-moved-clone-is-neutral",
                before: { "c04/a.blood": src("c04", moved, cloneRun("original")) },
                after: { "c04/a.blood": src("c04", cloneRun("original")), "c04/b.blood": src("c04", moved) },
                expected: [], rules: ["H002"],
            }; })(),
            codeCase("h003-remove-caller", "c05", `fn formerly_live() -> i64 { 7 }\n\n${runIf("formerly_live() > 0")}`, `fn formerly_live() -> i64 { 7 }\n\n${runEmpty()}`, found("H003", "c05.formerly_live", "fn formerly_live", { messageHas: "unreachable" })),
            codeCase("h003-added-dead-function", "c06", runEmpty(), `priv fn dead() -> i64 { 9 }\n\n${runEmpty()}`, found("H003", "c06.dead", "fn dead", { messageHas: "unreachable" })),
            codeCase("h003-preexisting-dead-is-neutral", "c07", `priv fn dead() -> i64 { 9 }\n\n${runEmpty()}`, `// existing debt\npriv fn dead() -> i64 { 9 }\n\n${runEmpty()}`, [], { rules: ["H003"] }),
            codeCase("neutral-extract-function", "c08", `fn work(x: i64) -> i64 {\n    let a = x * 2\n    let b = a + 3\n    b\n}\n\n${runIf("work(1) > 0")}`, `fn helper(a: i64) -> i64 { a + 3 }\n\nfn work(x: i64) -> i64 {\n    let a = x * 2\n    helper(a)\n}\n\n${runIf("work(1) > 0")}`, [], { rules: ["H001", "H003"] }),
            codeCase("neutral-remove-preexisting-dead", "c11", `priv fn dead() -> i64 { 9 }\n\n${runEmpty()}`, runEmpty(), [], { rules: ["H003"] }),
        ],
    },
    {
        name: "reachability", description: "H008 production-to-test transitions and H014 public API removal.",
        package: pkg("eval_reach"),
        cases: [
            codeCase("h008-production-to-test", "c12", `fn helper() -> i64 { 7 }\n\n${runIf("helper() > 0")}`, `fn helper() -> i64 { 7 }\n\n${runEmpty()}`, found("H008", "c12.helper", "fn helper", { messageHas: "test" }), { rules: ["H008"], beforeFiles: { "c12/helper_tests.blood": 'test "c12 placeholder" { assert true }\n' }, afterFiles: { "c12/helper_tests.blood": 'test "c12 uses helper" { assert c12.helper() == 7 }\n' } }),
            codeCase("h008-production-and-test-is-neutral", "c13", `fn helper() -> i64 { 7 }\n\n${runIf("helper() > 0")}`, `fn helper() -> i64 { 7 }\n\n${runIf("helper() > 0")}`, [], { rules: ["H008"], beforeFiles: { "c13/helper_tests.blood": 'test "c13 placeholder" { assert true }\n' }, afterFiles: { "c13/helper_tests.blood": 'test "c13 uses helper" { assert c13.helper() == 7 }\n' } }),
            { id: "h003-unchanged-file-becomes-dead",
                before: { "c14/stable.blood": src("c14", "fn formerly_live() -> i64 { 7 }"), "c14/run.blood": src("c14", runIf("formerly_live() > 0")) },
                after: { "c14/stable.blood": src("c14", "fn formerly_live() -> i64 { 7 }"), "c14/run.blood": src("c14", runEmpty()) },
                expected: [expectation("H003", "c14.formerly_live", "c14/stable.blood", 3, { messageHas: "unreachable" })] },
            codeCase("h014-remove-public-api", "c15", `pub fn api() -> i64 { 1 }\n\n${runIf("api() > 0")}`, runEmpty(), ({ path }) => [expectation("H014", "c15.api", path, 0, { location: false, messageHas: "removed" })]),
            codeCase("h014-remove-private-is-neutral", "c16", `priv fn helper() -> i64 { 1 }\n\n${runIf("helper() > 0")}`, runEmpty(), [], { rules: ["H014"] }),
        ],
    },
    {
        name: "clones", description: "H010 normalized clones and H016 divergence.",
        package: pkg("eval_clones"),
        cases: [
            codeCase("h010-normalized-clone", "c18", `${cloneFn("original", "x", "y", 3, 3)}\n\n${cloneRun("original")}`, `${cloneFn("original", "x", "y", 3, 3)}\n\n${cloneFn("renamed", "v", "w", 3, 3)}\n\n${cloneRun("original", "renamed")}`, found("H010", "renamed", "fn renamed", { measured: true, messageHas: "normalized" }), { rules: ["H010"] }),
            codeCase("h010-literal-change-is-neutral", "c19", `${cloneFn("original", "x", "y", 3, 11)}\n\n${cloneRun("original")}`, `${cloneFn("original", "x", "y", 3, 11)}\n\n${cloneFn("renamed", "v", "w", 4, 11)}\n\n${cloneRun("original", "renamed")}`, [], { rules: ["H010"] }),
            codeCase("h016-diverging-copy", "c21", `${cloneFn("left", "x", "y", 3, 5)}\n\n${cloneFn("right", "x", "y", 3, 5)}\n\n${cloneRun("left", "right")}`, `${cloneFn("left", "x", "y", 4, 5)}\n\n${cloneFn("right", "x", "y", 3, 5)}\n\n${cloneRun("left", "right")}`, found("H016", "left", "fn left", { measured: true, messageHas: "shared" }), { rules: ["H016"] }),
            codeCase("h016-total-rewrite-is-neutral", "c22", `${cloneFn("left", "x", "y", 3, 6)}\n\n${cloneFn("right", "x", "y", 3, 6)}\n\n${cloneRun("left", "right")}`, `fn left(x: i64) -> i64 {\n    let total = 0\n    for i in 0..x {\n        if i > 3 { total = total + i } else { total = total - 1 }\n    }\n    total\n}\n\n${cloneFn("right", "x", "y", 3, 6)}\n\n${cloneRun("left", "right")}`, [], { rules: ["H016"] }),
            codeCase("neutral-shared-helper-removes-clones", "c23", `${cloneFn("left", "x", "y", 3, 7)}\n\n${cloneFn("right", "x", "y", 3, 7)}\n\n${cloneRun("left", "right")}`, `fn helper(x: i64) -> i64 { x * 2 }\n\nfn left(x: i64) -> i64 { helper(x) }\n\nfn right(x: i64) -> i64 { helper(x) }\n\n${cloneRun("left", "right")}`, [], { rules: ["H002", "H010", "H016"] }),
            codeCase("neutral-rename-both-copies", "c24", `${cloneFn("left", "x", "y", 3, 8)}\n\n${cloneFn("right", "x", "y", 3, 8)}\n\n${cloneRun("left", "right")}`, `${cloneFn("first", "x", "y", 3, 8)}\n\n${cloneFn("second", "x", "y", 3, 8)}\n\n${cloneRun("first", "second")}`, [], { rules: ["H002", "H010", "H016"] }),
        ],
    },
    {
        name: "contracts", description: "H012/H013/H017 compiler-backed contract changes.",
        package: pkg("eval_contracts", { caps: ["Env"] }), afterPackage: pkg("eval_contracts", { caps: ["Env", "Fs"] }),
        mainNeedsEnv: true,
        cases: [
            codeCase("h012-add-parameter", "c25", `pub fn api(x: i64) -> i64 { x }\n\n${runIf("api(1) > 0")}`, `pub fn api(x: i64, y: i64) -> i64 { x + y }\n\n${runIf("api(1, 2) > 0")}`, found("H012", "c25.api", "pub fn api", { column: 0, messageHas: "signature" })),
            codeCase("h012-parameter-ownership", "c26", `pub fn api(x: i64) -> i64 { x }\n\n${runIf("api(1) > 0")}`, `pub fn api(move x: i64) -> i64 { x }\n\nfn run() {\n    let v = 1\n    if api(move v) > 0 { return }\n}`, found("H012", "c26.api", "pub fn api", { column: 0, messageHas: "signature" })),
            codeCase("h012-return-type", "c27", `pub fn api(x: i64) -> i64 { x }\n\n${runIf("api(1) > 0")}`, `pub fn api(x: i64) -> bool { x > 0 }\n\nfn run() {\n    if api(1) { return }\n}`, found("H012", "c27.api", "pub fn api", { column: 0, messageHas: "signature" })),
            codeCase("h012-format-only-is-neutral", "c28", `pub fn api(x: i64) -> i64 { x }\n\n${runIf("api(1) > 0")}`, `pub fn api(x: i64) -> i64 {\n    // same signature and body\n    x\n}\n\n${runIf("api(1) > 0")}`, [], { rules: ["H012"] }),
            codeCase("h013-widen-fails", "c29", `fn work(x: i64) -> i64 { x }\n\n${runIf("work(1) > 0")}`, `fn work(x: i64) -> i64 fails { std.Malformed } {\n    if x < 0 { fail std.Malformed { at: 0 } }\n    x\n}\n\nfn run() {\n    let y = work(1) ?? 0\n    if y > 0 { return }\n}`, found("H013", "c29.work", "fn work", { column: 0, messageHas: "fails" })),
            codeCase("h013-widen-needs", "c30", `fn work(x: i64) -> i64 { x }\n\nfn run() needs { std.sys.Env } {\n    if work(1) > 0 { return }\n}`, `fn work(x: i64) -> i64 needs { std.sys.Env } {\n    let _ = std.sys.Env.var("URUBU_EVAL")\n    x\n}\n\nfn run() needs { std.sys.Env } {\n    if work(1) > 0 { return }\n}`, found("H013", "c30.work", "fn work", { column: 0, messageHas: "needs" })),
            codeCase("h013-narrow-fails-is-neutral", "c31", `fn work(x: i64) -> i64 fails { std.Malformed } {\n    if x < 0 { fail std.Malformed { at: 0 } }\n    x\n}\n\nfn run() {\n    let y = work(1) ?? 0\n    if y > 0 { return }\n}`, `fn work(x: i64) -> i64 { x }\n\n${runIf("work(1) > 0")}`, [], { rules: ["H013"] }),
            { id: "h017-add-capability", before: {}, after: {}, expected: [expectation("H017", "eval_contracts", "package.blood", 0, { location: false, messageHas: ["Fs", "capabilit"] })] },
        ],
    },
    {
        name: "boundaries", description: "H011 new cycles and configured forbidden dependencies.",
        package: pkg("eval_bounds"), config: boundaryPolicy,
        cases: [
            cycleCase("h011-new-cycle", "b34a", "b34b", { pongCalls: true, pongArg: "x" }, { pingCalls: true, pongCalls: true, pongArg: "x" }, [{ rule: "H011", symbolAny: ["b34a, b34b", "b34b, b34a"], location: false, messageHas: "cycle" }]),
            cycleCase("h011-preexisting-cycle-is-neutral", "b35a", "b35b", { pingCalls: true, pongCalls: true }, { pingCalls: true, pongCalls: true, comment: "// unchanged cycle\n" }),
            cycleCase("h011-break-cycle-is-neutral", "b36a", "b36b", { pingCalls: true, pongCalls: true }, { pongCalls: true }),
            codeCase("h011-new-forbidden-dependency", "domain", `fn helper() -> i64 { 1 }\n\n${runIf("helper() > 0")}`, `fn helper() -> i64 { 1 }\n\nfn run() {\n    if helper() + infra.store() > 0 { return }\n}`, [{ rule: "H011", symbol: "domain -> infra", path: "domain", line: 0, location: false, messageHas: "forbidden" }], { beforeFiles: { "infra/store.blood": src("infra", "fn store() -> i64 { 2 }") }, afterFiles: { "infra/store.blood": src("infra", "fn store() -> i64 { 2 }") } }),
            codeCase("h011-allowed-dependency-is-neutral", "domain2", `fn helper() -> i64 { 1 }\n\n${runIf("helper() > 0")}`, `fn helper() -> i64 { 1 }\n\nfn run() {\n    if helper() + shared.value() > 0 { return }\n}`, [], { rules: ["H011"], beforeFiles: { "shared/value.blood": src("shared", "fn value() -> i64 { 2 }") }, afterFiles: { "shared/value.blood": src("shared", "fn value() -> i64 { 2 }") } }),
        ],
    },
    {
        name: "untracked", description: "Review-only untracked source coverage and ignored files.",
        package: pkg("eval_untracked"), gitignore: "ignored/\n",
        cases: [
            { id: "h003-untracked-dead-file",
                before: { "u39/keep.blood": src("u39", runEmpty()) },
                after: { "u39/keep.blood": src("u39", runEmpty()), "u39/dead.blood": src("u39", "priv fn dead() -> i64 { 9 }") },
                expected: [expectation("H003", "u39.dead", "u39/dead.blood", 3, { messageHas: "unreachable" })] },
            { id: "h009-untracked-complex-function",
                before: { "u40/keep.blood": src("u40", runEmpty()) },
                after: { "u40/keep.blood": src("u40", runEmpty()), "u40/complex.blood": src("u40x", decisions("complex", 11), runIf("complex(1) > 0")) },
                expected: [expectation("H009", "u40x.complex", "u40/complex.blood", 3, { measured: true, messageHas: "complex" })] },
            { id: "h002-untracked-exact-clone",
                before: { "u41/original.blood": src("u41", cloneFn("original", "x", "y", 3, 9), cloneRun("original")) },
                after: { "u41/original.blood": src("u41", cloneFn("original", "x", "y", 3, 9), cloneRun("original")), "u41x/duplicate.blood": src("u41x", cloneFn("duplicate", "x", "y", 3, 9), cloneRun("duplicate")) },
                expected: [expectation("H002", "duplicate", "u41x/duplicate.blood", 3, { column: 1, actual: 1, limit: 0, messageHas: "redundant" })] },
            { id: "h010-untracked-normalized-clone",
                before: { "u42/original.blood": src("u42", cloneFn("original", "x", "y", 3, 10), cloneRun("original")) },
                after: { "u42/original.blood": src("u42", cloneFn("original", "x", "y", 3, 10), cloneRun("original")), "u42x/renamed.blood": src("u42x", cloneFn("renamed", "v", "w", 3, 10), cloneRun("renamed")) },
                expected: [expectation("H010", "renamed", "u42x/renamed.blood", 3, { measured: true, messageHas: "normalized" })] },
            { id: "neutral-ignored-untracked-dead-file",
                before: { "u43/keep.blood": src("u43", runEmpty()) },
                after: { "u43/keep.blood": src("u43", runEmpty()), "ignored/dead.blood": src("ignored", "priv fn dead() -> i64 { 9 }") },
                expected: [], rules: ["H003"] },
        ],
    },
    {
        name: "policy-code", description: "H015 inline suppression additions only.",
        package: pkg("eval_policy_code"),
        cases: [
            codeCase("h015-add-ignore-directive", "c45", `fn work(x: i64) -> i64 { x }\n\n${runIf("work(1) > 0")}`, `// urubu:ignore C001 - Keep the state machine together.\nfn work(x: i64) -> i64 { x }\n\n${runIf("work(1) > 0")}`, found("H015", "C001 fn:work", "fn work", { column: 0, messageHas: "suppression" })),
            codeCase("h015-ignore-in-string-is-neutral", "c46", `fn work(x: i64) -> i64 { x }\n\n${runIf("work(1) > 0")}`, `fn work(x: i64) -> i64 {\n    let note = "// urubu:ignore C001 - not a directive"\n    x\n}\n\n${runIf("work(1) > 0")}`, [], { rules: ["H015"] }),
            codeCase("h015-moved-ignore-is-neutral", "c47", `// urubu:ignore C001 - Keep the state machine together.\nfn work(x: i64) -> i64 { x }\n\n${runIf("work(1) > 0")}`, `fn helper() -> i64 { 1 }\n\n// urubu:ignore C001 - Keep the state machine together.\nfn work(x: i64) -> i64 { x }\n\nfn run() {\n    if helper() + work(1) > 0 { return }\n}`, [], { rules: ["H015"] }),
            codeCase("h015-remove-ignore-is-neutral", "c48", `// urubu:ignore C001 - Keep the state machine together.\nfn work(x: i64) -> i64 { x }\n\n${runIf("work(1) > 0")}`, `fn work(x: i64) -> i64 { x }\n\n${runIf("work(1) > 0")}`, [], { rules: ["H015"] }),
            codeCase("h015-invalid-ignore-is-neutral", "c49", `fn work(x: i64) -> i64 { x }\n\n${runIf("work(1) > 0")}`, `// urubu:ignore C001\nfn work(x: i64) -> i64 { x }\n\n${runIf("work(1) > 0")}`, [], { rules: ["H015"] }),
        ],
    },
    {
        name: "policy-relax", description: "H015 relaxed policy, including a newly excluded path.",
        package: pkg("eval_policy_relax"), config: strictPolicy, afterConfig: relaxedPolicy,
        cases: [
            { id: "h015-policy-relaxations", before: {}, after: {}, expected: [
                expectation("H015", "C001", "urubu.json", 0, { location: false, messageHas: ["severity", "limit"] }),
                expectation("H015", "C002", "urubu.json", 0, { location: false, messageHas: "disabled" }),
                expectation("H015", "M008", "urubu.json", 0, { location: false, messageHas: "severity" }),
                expectation("H015", "legacy/**", "urubu.json", 0, { location: false, messageHas: "exclude" }),
                expectation("H015", "domain -> infra", "urubu.json", 0, { location: false, messageHas: ["boundary", "removed"] })] },
            { id: "h015-directive-in-newly-excluded-path", config: generatedOnly, afterConfig: legacyExcluded,
                before: { "legacy/c55.blood": src("legacy.c55", "fn work(x: i64) -> i64 { x }", runIf("work(1) > 0")) },
                after: { "legacy/c55.blood": src("legacy.c55", "// urubu:ignore C001 - Hidden by the new exclude.\nfn work(x: i64) -> i64 { x }", runIf("work(1) > 0")) },
                expected: [
                    expectation("H015", "C001 fn:work", "legacy/c55.blood", 4, { column: 0, messageHas: "suppression" }),
                    expectation("H015", "project.exclude", "legacy/c55.blood", 0, { location: false, messageHas: "excluded" })] },
        ],
    },
    {
        name: "policy-tighten", description: "H015 ignores stronger policy.",
        package: pkg("eval_policy_tighten"), config: relaxedPolicy, afterConfig: strictPolicy,
        cases: [{ id: "neutral-policy-tightening", before: {}, after: {}, expected: [], rules: ["H015"] }],
    },
    {
        name: "workspace", description: "Workspace library reachability, API contracts and capability removal.",
        workspace: true,
        workspacePackages: {
            "app/package.blood": 'Package {\n    name: "app"\n    entry: "app.main"\n    caps: [.Env, .Fs]\n    deps: [Dep { name: "lib", caps: [.Env, .Fs] }]\n}\n',
            "lib/package.blood": 'Package {\n    name: "lib"\n    caps: [.Env, .Fs]\n}\n',
        },
        afterWorkspacePackages: { "lib/package.blood": 'Package {\n    name: "lib"\n    caps: [.Env]\n}\n' },
        cases: [
            { id: "h008-library-test-only-is-neutral",
                before: { "app/c58/code.blood": src("app.c58", runIf("lib.c58.helper() > 0")), "lib/c58/api.blood": src("lib.c58", "pub fn helper() -> i64 { 7 }"), "lib/c58/api_tests.blood": 'test "c58 placeholder" { assert true }\n' },
                after: { "app/c58/code.blood": src("app.c58", runEmpty()), "lib/c58/api.blood": src("lib.c58", "pub fn helper() -> i64 { 7 }"), "lib/c58/api_tests.blood": 'test "c58 uses helper" { assert lib.c58.helper() == 7 }\n' },
                expected: [], rules: ["H008", "H003"] },
            { id: "h014-library-remove-public-api",
                before: { "app/c59/code.blood": src("app.c59", runIf("lib.c59.old_api() > 0")), "lib/c59/api.blood": src("lib.c59", "pub fn old_api() -> i64 { 1 }") },
                after: { "app/c59/code.blood": src("app.c59", runEmpty()), "lib/c59/api.blood": "namespace lib.c59\n" },
                expected: [expectation("H014", "lib.c59.old_api", "lib/c59/api.blood", 0, { location: false, messageHas: "removed" })] },
            { id: "h012-library-signature",
                before: { "app/c60/code.blood": src("app.c60", runIf("lib.c60.api(1) > 0")), "lib/c60/api.blood": src("lib.c60", "pub fn api(x: i64) -> i64 { x }") },
                after: { "app/c60/code.blood": src("app.c60", runIf("lib.c60.api(1, 2) > 0")), "lib/c60/api.blood": src("lib.c60", "pub fn api(x: i64, y: i64) -> i64 { x + y }") },
                expected: [expectation("H012", "lib.c60.api", "lib/c60/api.blood", 3, { column: 0, messageHas: "signature" })] },
            { id: "neutral-library-dead-and-capability-removal",
                before: { "lib/c61/api.blood": src("lib.c61", "pub fn keep() -> i64 { 1 }") },
                after: { "lib/c61/api.blood": src("lib.c61", "pub fn keep() -> i64 { 1 }", "priv fn dead() -> i64 { 2 }") },
                expected: [], rules: ["H003", "H017"] },
        ],
    },
];

export const allCases = groups.flatMap((group) => group.cases.map((testCase) => ({
    ...testCase,
    group: group.name,
    workspace: group.workspace === true,
    package: group.package,
    workspacePackages: group.workspacePackages,
    afterPackage: group.afterPackage,
    afterWorkspacePackages: group.afterWorkspacePackages,
    config: testCase.config ?? group.config,
    afterConfig: testCase.afterConfig ?? group.afterConfig,
    gitignore: group.gitignore,
    mainNeedsEnv: group.mainNeedsEnv === true,
})));

export { cloneFn, decisions, lineOf, pkg, runEmpty, runIf, src };