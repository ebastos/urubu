(() => {
  const scan = window.URUBU_SCAN;

  const $ = (sel, root = document) => root.querySelector(sel);
  const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];

  function esc(value) {
    return String(value)
      .replaceAll("&", "&amp;")
      .replaceAll("<", "&lt;")
      .replaceAll(">", "&gt;")
      .replaceAll('"', "&quot;");
  }

  function familyCounts(findings) {
    const counts = { D: 0, C: 0, R: 0, A: 0, M: 0, H: 0 };
    for (const f of findings) counts[f.rule[0]] += 1;
    return counts;
  }

  function buckets(findings) {
    const spec = [
      ["1–5", (n) => n >= 1 && n <= 5],
      ["6–10", (n) => n >= 6 && n <= 10],
      ["11–15", (n) => n >= 11 && n <= 15],
      ["16–20", (n) => n >= 16 && n <= 20],
      ["21–30", (n) => n >= 21 && n <= 30],
      ["31+", (n) => n >= 31],
    ];
    return spec.map(([label, test]) => ({
      label,
      items: findings.filter((f) => test(f.actual)),
    }));
  }

  function renderBars(root, rows, max, onPick) {
    root.replaceChildren();
    for (const row of rows) {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "bar-row";
      btn.setAttribute("aria-pressed", "false");
      const width = row.value && max ? Math.max(2, (row.value / max) * 100) : 0;
      btn.innerHTML = `<span class="bar-label"></span><span class="bar-track"><span class="bar-fill${row.ok ? " is-ok" : ""}"></span></span><span class="bar-value"></span>`;
      btn.querySelector(".bar-label").textContent = row.label;
      btn.querySelector(".bar-fill").style.setProperty("--w", width + "%");
      btn.querySelector(".bar-value").textContent = String(row.value);
      btn.addEventListener("click", () => {
        $$(".bar-row", root).forEach((el) => el.setAttribute("aria-pressed", "false"));
        btn.setAttribute("aria-pressed", "true");
        onPick(row);
      });
      root.append(btn);
    }
  }

  function loc(f) {
    if (f.line > 0 && f.column > 0) return `${f.path}:${f.line}:${f.column}`;
    if (f.line > 0) return `${f.path}:${f.line}`;
    return f.path;
  }

  const familyRoot = $("#family-chart");
  const familyReadout = $("#family-readout");
  const familyTabs = $$("[data-family-scan]");
  let familyScan = "urubu";

  function showFamilies() {
    const findings = familyScan === "procnet" ? scan.procnetCheck.findings : scan.urubuCheck.findings;
    const counts = familyCounts(findings);
    const rows = [
      ["D reachability", counts.D],
      ["C complexity", counts.C],
      ["R duplication", counts.R],
      ["A architecture", counts.A],
      ["M smells", counts.M],
      ["H git history", counts.H],
    ].map(([label, value]) => ({ label, value, items: findings.filter((f) => f.rule.startsWith(label[0])) }));
    const max = Math.max(...rows.map((r) => r.value), 1);
    renderBars(familyRoot, rows, max, (row) => {
      if (!row.items.length) {
        familyReadout.innerHTML = `<strong>${esc(row.label)}</strong> reported 0 findings in this scan.`;
        return;
      }
      const sample = row.items.slice(0, 6).map((f) => `${esc(loc(f))} [${esc(f.rule)}] ${esc(f.symbol || f.message)}`).join("<br>");
      familyReadout.innerHTML = `<strong>${esc(row.value)}</strong> ${esc(row.label)} findings. First rows:<br>${sample}`;
    });
    familyReadout.textContent = `${findings.length} findings from urubu check. Select a family.`;
  }

  if (scan) {
    familyTabs.forEach((tab) => {
      tab.addEventListener("click", () => {
        familyScan = tab.dataset.familyScan;
        familyTabs.forEach((t) => t.setAttribute("aria-selected", String(t === tab)));
        showFamilies();
      });
    });
  }

  const histRoot = $("#c001-chart");
  const histReadout = $("#c001-readout");
  const histTabs = $$("[data-c001-scan]");
  let histScan = "procnet";

  function showHist() {
    const findings = histScan === "urubu" ? scan.urubuC001.findings : scan.procnetC001.findings;
    const groups = buckets(findings);
    const max = Math.max(...groups.map((g) => g.items.length), 1);
    renderBars(
      histRoot,
      groups.map((g) => ({
        label: g.label,
        value: g.items.length,
        items: g.items,
        ok: g.label === "1–5" || g.label === "6–10",
      })),
      max,
      (row) => {
        const over = row.items.filter((f) => f.actual > 10).length;
        const names = row.items
          .slice()
          .sort((a, b) => b.actual - a.actual)
          .slice(0, 8)
          .map((f) => `${esc(f.actual)}  ${esc(f.path)}:${esc(f.line)}  ${esc(f.symbol)}`)
          .join("<br>");
        histReadout.innerHTML = `<strong>${esc(row.value)}</strong> functions with cyclomatic complexity ${esc(row.label)}. ${esc(over)} sit above the default C001 limit of 10.<br>${names || "No functions in this bucket."}`;
      }
    );
    const over = findings.filter((f) => f.actual > 10).length;
    const peak = findings.reduce((m, f) => Math.max(m, f.actual), 0);
    histReadout.textContent = `${findings.length} C001 measurements. ${over} above 10. Peak ${peak}. Select a bucket.`;
  }

  if (scan) {
    histTabs.forEach((tab) => {
      tab.addEventListener("click", () => {
        histScan = tab.dataset.c001Scan;
        histTabs.forEach((t) => t.setAttribute("aria-selected", String(t === tab)));
        showHist();
      });
    });
  }

  const topRoot = $("#top-chart");
  const topReadout = $("#top-readout");
  function showTop() {
    const items = scan.urubuC001.findings.slice().sort((a, b) => b.actual - a.actual).slice(0, 8);
    const max = Math.max(...items.map((f) => f.actual), 10);
    renderBars(
      topRoot,
      items.map((f) => ({
        label: f.symbol.replace(/^urubu\./, ""),
        value: f.actual,
        finding: f,
      })),
      max,
      (row) => {
        const f = row.finding;
        topReadout.innerHTML = `<strong>${esc(loc(f))}</strong> ${esc(f.symbol)}: cyclomatic complexity ${esc(f.actual)}, default limit ${esc(f.limit)}. A finding is a review prompt, not proof the function is wrong.`;
      }
    );
    $$(".bar-track", topRoot).forEach((track) => {
      track.classList.add("limit-line");
      track.style.setProperty("--limit", (10 / max) * 100 + "%");
    });
  }

  const ruleFilter = $$("[data-rule-family]");
  const ruleItems = $$("#rule-list article");
  ruleFilter.forEach((tab) => {
    tab.addEventListener("click", () => {
      const fam = tab.dataset.ruleFamily;
      ruleFilter.forEach((t) => t.setAttribute("aria-selected", String(t === tab)));
      ruleItems.forEach((item) => {
        item.hidden = fam !== "*" && item.dataset.family !== fam;
      });
    });
  });

  async function copy(button, target) {
    const text = target.innerText.trim();
    const tip = button.nextElementSibling;
    const timers = copy.timers || (copy.timers = new WeakMap());
    clearTimeout(timers.get(button));
    button.removeAttribute("data-copied");
    button.removeAttribute("data-failed");
    tip.textContent = "";
    try {
      await navigator.clipboard.writeText(text);
      button.setAttribute("data-copied", "");
      requestAnimationFrame(() => {
        tip.textContent = "Copied";
      });
    } catch {
      button.setAttribute("data-failed", "");
      requestAnimationFrame(() => {
        tip.textContent = "Copy failed";
      });
    }
    timers.set(
      button,
      setTimeout(() => {
        button.removeAttribute("data-copied");
        button.removeAttribute("data-failed");
        tip.textContent = "";
      }, 2000)
    );
  }

  document.addEventListener(
    "command",
    (event) => {
      if (event.command === "--copy") copy(event.source, event.target);
    },
    true
  );

  $$("[data-copy-fallback]").forEach((button) => {
    button.addEventListener("click", () => {
      if (window.CommandEvent) return;
      const target = document.getElementById(button.getAttribute("commandfor"));
      if (target) copy(button, target);
    });
  });

  if (scan) {
    showFamilies();
    showHist();
    showTop();
  }
})();
