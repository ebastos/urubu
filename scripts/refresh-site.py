#!/usr/bin/env python3
"""Refresh site/scan-data.js and scan-derived tables/metadata in site/index.html.

Runs Urubu locally (never executes target apps or tests) and updates:
  - site/scan-data.js
  - Version, Blood version, rule count, scan commit, scan date, C001 bucket
    fallback table, findings-by-rule table, top-8 C001 table, and hotspots block
    in site/index.html.

Editorial prose (new rule cards, command table entries, config snippets) stays
under maintainer control.
"""

import argparse
import collections
import datetime
import html
import json
import pathlib
import re
import subprocess
import sys


RULE_LABELS = {
    "D001": "unreachable definition",
    "D002": "test-only definition",
    "D003": "unreachable chain",
    "D004": "orphan module",
    "D005": "unwired export",
    "D006": "unobserved dependency",
    "C001": "cyclomatic complexity",
    "C002": "cognitive complexity",
    "C003": "nesting depth",
    "C004": "function length",
    "C005": "parameter count",
    "C006": "expression count",
    "C007": "branch count",
    "C008": "effect and failure surface",
    "R001": "identical bodies",
    "R002": "normalized clones",
    "R003": "small identical bodies",
    "R004": "near clones",
    "R005": "repeated calls",
    "A001": "dependency cycle",
    "A002": "fan-out",
    "A003": "fan-in",
    "A004": "module coupling",
    "A005": "forbidden dependency",
    "A006": "dependency chain depth",
    "A007": "isolated module",
    "A008": "forbidden effect",
    "M001": "thin wrapper",
    "M002": "file length",
    "M003": "module size",
    "M004": "public module surface",
    "M005": "single-use helper",
    "M006": "fragmentation",
    "M007": "commented-out code",
    "M008": "TODO/FIXME marker",
    "M009": "collapsible condition",
}


def run_cmd(argv: list[str], cwd: pathlib.Path | None = None, ok_codes: tuple[int, ...] = (0,)) -> str:
    proc = subprocess.run(argv, cwd=cwd, capture_output=True, text=True)
    if proc.returncode not in ok_codes:
        err = proc.stderr.strip() or proc.stdout.strip()
        sys.exit(f"refresh-site: command {' '.join(argv)} failed (exit {proc.returncode}): {err}")
    return proc.stdout


def parse_scan_json(raw: str, label: str) -> dict:
    try:
        data = json.loads(raw)
    except json.JSONDecodeError as exc:
        sys.exit(f"refresh-site: invalid JSON from {label}: {exc}")
    if data.get("schema_version") != 1 or not isinstance(data.get("findings"), list):
        sys.exit(f"refresh-site: unexpected JSON v1 shape from {label}")
    if data.get("count") != len(data["findings"]):
        sys.exit(f"refresh-site: count mismatch from {label}")
    return {"count": data["count"], "findings": data["findings"]}


def load_existing_scan(path: pathlib.Path) -> dict:
    raw = path.read_text(encoding="utf-8").strip()
    prefix = "window.URUBU_SCAN = "
    if not raw.startswith(prefix):
        sys.exit(f"refresh-site: unexpected header in {path}")
    return json.loads(raw[len(prefix):].rstrip(";"))


def format_human_date(iso_date: str) -> str:
    dt = datetime.date.fromisoformat(iso_date)
    return f"{dt.day} {dt.strftime('%B %Y')}"


def c001_buckets(findings: list[dict]) -> list[int]:
    ranges = [
        lambda n: 1 <= n <= 5,
        lambda n: 6 <= n <= 10,
        lambda n: 11 <= n <= 15,
        lambda n: 16 <= n <= 20,
        lambda n: 21 <= n <= 30,
        lambda n: n >= 31,
    ]
    return [sum(1 for f in findings if pred(f["actual"])) for pred in ranges]


def sub_required(text: str, pattern: str, replacement: str, expected: int, label: str) -> str:
    updated, count = re.subn(pattern, replacement, text, flags=re.MULTILINE | re.DOTALL)
    if count != expected:
        sys.exit(f"refresh-site: site/index.html: expected {expected} match(es) for {label}, found {count}")
    return updated


def main() -> None:
    parser = argparse.ArgumentParser(description="Refresh site/scan-data.js and site/index.html scan tables.")
    parser.add_argument("--urubu", default="./urubu", help="Path to urubu executable (default: ./urubu)")
    parser.add_argument("--procnet", default="../blood-procnet", help="Path to blood-procnet checkout")
    parser.add_argument("--commit", default="", help="Override recorded Urubu short commit SHA")
    parser.add_argument("--date", default=datetime.date.today().isoformat(), help="Capture date YYYY-MM-DD")
    args = parser.parse_args()

    root = pathlib.Path(__file__).resolve().parent.parent
    urubu_bin = str((root / args.urubu).resolve()) if not pathlib.Path(args.urubu).is_absolute() else args.urubu
    if not pathlib.Path(urubu_bin).is_file():
        sys.exit(f"refresh-site: urubu binary not found at {urubu_bin}; run 'blood build -o urubu' first")

    pkg_text = (root / "package.blood").read_text(encoding="utf-8")
    ver_match = re.search(r'^\s*version:\s*"([0-9]+\.[0-9]+\.[0-9]+)"', pkg_text, re.MULTILINE)
    if not ver_match:
        sys.exit("refresh-site: could not read version from package.blood")
    urubu_ver = ver_match.group(1)

    cli_ver = run_cmd([urubu_bin, "--version"], cwd=root).strip()
    if cli_ver != f"urubu {urubu_ver}":
        sys.exit(f"refresh-site: binary reports '{cli_ver}', expected 'urubu {urubu_ver}'; rebuild ./urubu first")

    blood_raw = run_cmd(["blood", "--version"], cwd=root).strip()
    blood_match = re.search(r"blood\s+([0-9]+\.[0-9]+\.[0-9]+)", blood_raw)
    if not blood_match:
        sys.exit(f"refresh-site: could not parse blood version from '{blood_raw}'")
    blood_ver = blood_match.group(1)

    git_raw = run_cmd(["git", "--version"], cwd=root).strip()
    git_match = re.search(r"git version\s+([0-9]+\.[0-9]+(?:\.[0-9]+)?)", git_raw)
    if not git_match:
        sys.exit(f"refresh-site: could not parse git version from '{git_raw}'")
    git_ver = git_match.group(1)

    commit = args.commit or run_cmd(["git", "rev-parse", "--short", "HEAD"], cwd=root).strip()
    human_date = format_human_date(args.date)
    rules_out = run_cmd([urubu_bin, "rules"], cwd=root)
    rule_count = len([line for line in rules_out.splitlines() if line.strip()])

    urubu_check = parse_scan_json(
        run_cmd([urubu_bin, "check", ".", "--format", "json", "--fail-on", "never"], cwd=root, ok_codes=(0,)),
        "urubu check .",
    )
    urubu_c001 = parse_scan_json(
        run_cmd([urubu_bin, "stats", ".", "--select", "C001", "--format", "json"], cwd=root, ok_codes=(0,)),
        "urubu stats C001",
    )
    urubu_c002 = parse_scan_json(
        run_cmd([urubu_bin, "stats", ".", "--select", "C002", "--format", "json"], cwd=root, ok_codes=(0,)),
        "urubu stats C002",
    )
    hotspots_json = parse_scan_json(
        run_cmd([urubu_bin, "hotspots", ".", "--format", "json", "--fail-on", "never"], cwd=root, ok_codes=(0,)),
        "urubu hotspots .",
    )
    hotspots_human = run_cmd([urubu_bin, "hotspots", ".", "--format", "human", "--fail-on", "never"], cwd=root, ok_codes=(0,))

    scan_path = root / "site/scan-data.js"
    existing = load_existing_scan(scan_path)
    procnet_dir = (root / args.procnet).resolve()
    if procnet_dir.is_dir() and (procnet_dir / "package.blood").is_file():
        procnet_check = parse_scan_json(
            run_cmd([urubu_bin, "check", str(procnet_dir), "--format", "json", "--fail-on", "never"], cwd=root, ok_codes=(0,)),
            "procnet check",
        )
        procnet_c001 = parse_scan_json(
            run_cmd([urubu_bin, "stats", str(procnet_dir), "--select", "C001", "--format", "json"], cwd=root, ok_codes=(0,)),
            "procnet stats C001",
        )
        procnet_commit = run_cmd(["git", "-C", str(procnet_dir), "rev-parse", "--short", "HEAD"]).strip()
    else:
        print(f"refresh-site: {procnet_dir} not found; preserving existing procnet scan data", file=sys.stderr)
        procnet_check = existing["procnetCheck"]
        procnet_c001 = existing["procnetC001"]
        procnet_commit = ""

    payload = {
        "captured": args.date,
        "urubu": urubu_ver,
        "blood": blood_ver,
        "git": git_ver,
        "commit": commit,
        "urubuCheck": urubu_check,
        "procnetCheck": procnet_check,
        "urubuC001": urubu_c001,
        "procnetC001": procnet_c001,
        "urubuC002": urubu_c002,
    }
    scan_path.write_text(
        "window.URUBU_SCAN = " + json.dumps(payload, separators=(",", ":"), ensure_ascii=False) + ";\n",
        encoding="utf-8",
    )

    index_path = root / "site/index.html"
    doc = index_path.read_text(encoding="utf-8")

    # Version & toolchain metadata
    doc = sub_required(doc, r"(<title>Urubu )[0-9]+\.[0-9]+\.[0-9]+( · local code health checker for Blood</title>)", rf"\g<1>{urubu_ver}\g<2>", 1, "title version")
    doc = sub_required(doc, r'(<a href="#main">urubu )[0-9]+\.[0-9]+\.[0-9]+(</a>)', rf"\g<1>{urubu_ver}\g<2>", 1, "header version")
    doc = sub_required(doc, r'(<p class="note">Urubu )[0-9]+\.[0-9]+\.[0-9]+( · requires Blood )[0-9]+\.[0-9]+\.[0-9]+( \(and Git 2\.45\+ for historical comparisons\)\.</p>)', rf"\g<1>{urubu_ver}\g<2>{blood_ver}\g<3>", 1, "hero note")
    doc = sub_required(doc, r'(<span class="chip">rules <strong>)[0-9]+(</strong></span>)', rf"\g<1>{rule_count}\g<2>", 1, "rule chip")
    doc = sub_required(doc, r'(<code>URUBU_VERSION=)[0-9]+\.[0-9]+\.[0-9]+(</code>)', rf"\g<1>{urubu_ver}\g<2>", 1, "install pin")
    doc = sub_required(doc, r'(https://github\.com/ebastos/urubu/releases/tag/v)[0-9]+\.[0-9]+\.[0-9]+(">GitHub v)[0-9]+\.[0-9]+\.[0-9]+( release</a>)', rf"\g<1>{urubu_ver}\g<2>{urubu_ver}\g<3>", 1, "release link")
    doc = sub_required(doc, r"(Clone the repo with Blood )[0-9]+\.[0-9]+\.[0-9]+( on PATH\.)", rf"\g<1>{blood_ver}\g<2>", 1, "build blood version")
    doc = sub_required(doc, r"(<h2>)[0-9]+( implemented checks</h2>)", rf"\g<1>{rule_count}\g<2>", 1, "rules heading")
    doc = sub_required(doc, r'(/docs/rules\.md">)[0-9]+(-rule guide</a>)', rf"\g<1>{rule_count}\g<2>", 1, "rules link count")
    doc = sub_required(doc, r"(<span>Urubu )[0-9]+\.[0-9]+\.[0-9]+( · scans from commit )[0-9a-f]+( · )[^<]+(</span>)", rf"\g<1>{urubu_ver}\g<2>{commit}\g<3>{human_date}\g<4>", 1, "footer")

    # Graphs intro
    procnet_fn_count = procnet_c001["count"]
    urubu_fn_count = urubu_c001["count"]
    if procnet_commit:
        doc = sub_required(
            doc,
            r"(Urubu measured )[0-9]+( functions in <code>blood-procnet</code> at commit <code>)[0-9a-f]+(</code>\s+and )[0-9]+( in its own codebase at commit <code>)[0-9a-f]+(</code>\.)",
            rf"\g<1>{procnet_fn_count}\g<2>{procnet_commit}\g<3>{urubu_fn_count}\g<4>{commit}\g<5>",
            1,
            "graphs intro",
        )
    else:
        doc = sub_required(
            doc,
            r"(and )[0-9]+( in its own codebase at commit <code>)[0-9a-f]+(</code>\.)",
            rf"\g<1>{urubu_fn_count}\g<2>{commit}\g<3>",
            1,
            "graphs intro urubu count",
        )

    # C001 readout & noscript table
    procnet_over = sum(1 for f in procnet_c001["findings"] if f["actual"] > 10)
    procnet_peak = max((f["actual"] for f in procnet_c001["findings"]), default=0)
    doc = sub_required(
        doc,
        r'(<p class="readout" id="c001-readout">)[^<]+(</p>)',
        rf"\g<1>{procnet_fn_count} C001 measurements on blood-procnet. {procnet_over} above 10. Peak {procnet_peak}.\g<2>",
        1,
        "c001 readout",
    )
    pb = c001_buckets(procnet_c001["findings"])
    ub = c001_buckets(urubu_c001["findings"])
    bucket_rows = (
        f'                <tr><td>blood-procnet, {procnet_fn_count} functions</td>'
        + "".join(f'<td class="num">{n}</td>' for n in pb)
        + "</tr>\n"
        f'                <tr><td>urubu, {urubu_fn_count} functions</td>'
        + "".join(f'<td class="num">{n}</td>' for n in ub)
        + "</tr>"
    )
    doc = sub_required(
        doc,
        r"(<caption>C001 buckets without JavaScript</caption>\s*<thead>.*?</thead>\s*<tbody>\n).*?(\n\s*</tbody>)",
        rf"\g<1>{bucket_rows}\g<2>",
        1,
        "noscript C001 table",
    )

    # Findings by family summary & rule table
    total_findings = urubu_check["count"]
    warns = sum(1 for f in urubu_check["findings"] if f["severity"] == "warning")
    errs = sum(1 for f in urubu_check["findings"] if f["severity"] == "error")
    infos = sum(1 for f in urubu_check["findings"] if f["severity"] == "info")
    c_count = sum(1 for f in urubu_check["findings"] if f["rule"].startswith("C"))
    sev_parts = []
    if errs:
        sev_parts.append(f"{errs} error" + ("s" if errs != 1 else ""))
    if warns:
        sev_parts.append(f"{warns} warning" + ("s" if warns != 1 else ""))
    if infos:
        sev_parts.append(f"{infos} informational finding" + ("s" if infos != 1 else ""))
    sev_summary = " and ".join(sev_parts) if len(sev_parts) <= 2 else ", ".join(sev_parts[:-1]) + f" and {sev_parts[-1]}"
    doc = sub_required(
        doc,
        r"(<h3>findings by family</h3>\s*<p>\n          )Urubu reported .*?(\n        </p>)",
        rf"\g<1>Urubu reported {sev_summary} in its own code.\n          Complexity rules accounted for {c_count} of the {total_findings} findings.\g<2>",
        1,
        "findings by family summary",
    )
    doc = sub_required(
        doc,
        r'(<p class="readout" id="family-readout">)[^<]+(</p>)',
        rf"\g<1>{total_findings} findings from urubu check. Select a family.\g<2>",
        1,
        "family readout",
    )
    by_rule = collections.Counter(f["rule"] for f in urubu_check["findings"])
    rule_rows = "\n".join(
        f'              <tr><td>{html.escape(rule)} {html.escape(RULE_LABELS.get(rule, rule))}</td><td class="num">{cnt}</td></tr>'
        for rule, cnt in sorted(by_rule.items(), key=lambda kv: (-kv[1], kv[0]))
    )
    doc = sub_required(
        doc,
        r"(<caption>urubu check \. on )[^<]+(</caption>\s*<thead>.*?</thead>\s*<tbody>\n).*?(\n\s*</tbody>)",
        rf"\g<1>{human_date}\g<2>{rule_rows}\g<3>",
        1,
        "findings by rule table",
    )

    # Top 8 C001 table & peak description
    top8 = sorted(urubu_c001["findings"], key=lambda f: (-f["actual"], f["path"], f["line"], f["symbol"]))[:8]
    peak = top8[0]
    peak_short = peak["symbol"].removeprefix("urubu.")
    doc = sub_required(
        doc,
        r"(<h3>highest C001 values in Urubu</h3>\s*<p>The white tick marks the default limit of 10\. Peak complexity is )[0-9]+( in <code>)[^<]+(</code>)",
        rf"\g<1>{peak['actual']}\g<2>{html.escape(peak_short)}\g<3>",
        1,
        "top C001 peak",
    )
    top_rows = "\n".join(
        f"              <tr><td>{html.escape(f['symbol'].removeprefix('urubu.'))}</td>"
        f"<td>{html.escape(f['path'])}:{f['line']}</td>"
        f'<td class="num">{f["actual"]}</td><td class="num">{f["limit"]}</td></tr>'
        for f in top8
    )
    doc = sub_required(
        doc,
        r"(<caption>Top C001 measurements from urubu stats \. --select C001</caption>\s*<thead>.*?</thead>\s*<tbody>\n).*?(\n\s*</tbody>)",
        rf"\g<1>{top_rows}\g<2>",
        1,
        "top C001 table",
    )

    # Hotspots block
    hs_findings = hotspots_json["findings"]
    hs_files = sorted({f["path"] for f in hs_findings})
    hs_lines = [line for line in hotspots_human.splitlines() if line.strip() and not line.startswith("Urubu:")]
    hs_html_lines = "<br>\n          ".join(html.escape(line) for line in hs_lines)
    top_h005 = max((f for f in hs_findings if f["rule"] == "H005"), key=lambda f: f["actual"], default=None)
    if top_h005:
        m_touch = re.search(r"(\d+) touches × peak cyclomatic complexity (\d+)", top_h005["message"])
        if m_touch:
            hs_lead = (
                f"On Urubu, <code>urubu hotspots .</code> reports {len(hs_findings)} findings across {len(hs_files)} files.\n"
                f"          Start with <code>{html.escape(top_h005['path'])}</code>. It changed {m_touch.group(1)} times in the last 100 non-merge commits,\n"
                f"          and its most complex function has a C001 value of {m_touch.group(2)}."
            )
        else:
            hs_lead = f"On Urubu, <code>urubu hotspots .</code> reports {len(hs_findings)} findings across {len(hs_files)} files."
    else:
        hs_lead = f"On Urubu, <code>urubu hotspots .</code> reports {len(hs_findings)} findings across {len(hs_files)} files."
    doc = sub_required(
        doc,
        r'(<h3>hotspots</h3>\s*<p>\n          ).*?(\n        </p>\s*<div class="finding">\n          ).*?(\n        </div>)',
        rf"\g<1>{hs_lead}\g<2>{hs_html_lines}\g<3>",
        1,
        "hotspots section",
    )

    index_path.write_text(doc, encoding="utf-8")
    print(
        f"Refreshed site/scan-data.js and site/index.html for Urubu {urubu_ver} "
        f"(commit {commit}, Blood {blood_ver}, {rule_count} rules, "
        f"{total_findings} check findings, {urubu_fn_count} Urubu C001, {len(hs_findings)} hotspots)."
    )


if __name__ == "__main__":
    main()
