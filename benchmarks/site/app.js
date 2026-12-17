"use strict";
/* NumLeanPerf BLAS result viewer. No dependencies. The pure data functions are exported for node tests. */

const IMPLS = [
  { id: "lean-native", color: "--s-lean-native", marker: "circle", dash: "" },
  { id: "lean-fast", color: "--s-lean-fast", marker: "square", dash: "6 3" },
  { id: "c-naive", color: "--s-c-naive", marker: "triangle", dash: "" },
  { id: "numlean-cpu", color: "--s-numlean-cpu", marker: "diamond", dash: "" },
  { id: "numlean-cpu-mt", color: "--s-numlean-cpu-mt", marker: "diamond", dash: "6 3" },
  { id: "numlean-opencl-gen", color: "--s-numlean-opencl-gen", marker: "cross", dash: "6 3" },
  { id: "openblas", color: "--s-openblas", marker: "circle", dash: "2 3" },
  { id: "openblas-mt", color: "--s-openblas-mt", marker: "circle", dash: "6 3" },
  { id: "cublas", color: "--s-cublas", marker: "square", dash: "" },
];
const IMPL_INFO = Object.fromEntries(IMPLS.map((i) => [i.id, i]));

/* ---------- pure helpers ---------- */

/** Points per implementation for one view: {impl: [{n, median, min, mean, stddev, samples, gflops}]} sorted by n. */
function seriesFor(doc, kernel, layout, prec) {
  const out = {};
  for (const r of doc.results) {
    if (r.kernel !== kernel || r.layout !== layout || r.prec !== prec) continue;
    (out[r.impl] = out[r.impl] || []).push(r);
  }
  for (const k of Object.keys(out)) out[k].sort((a, b) => a.n - b.n);
  return out;
}

function skippedFor(doc, kernel, layout, prec) {
  const out = {};
  for (const s of doc.skipped || []) {
    if (s.kernel !== kernel || s.layout !== layout || s.prec !== prec) continue;
    (out[s.impl] = out[s.impl] || {})[s.n] = s.reason;
  }
  return out;
}

function metricValue(metric, p, baseByN) {
  if (metric === "time") return p.median;
  if (metric === "gflops") return p.gflops;
  const b = baseByN && baseByN.get(p.n);
  return b ? b / p.median : null; // speedup vs baseline
}

function viewsOf(doc) {
  const set = new Set(doc.results.map((r) => `${r.kernel}|${r.layout}|${r.prec}`));
  return [...set].map((s) => s.split("|"));
}

function defaultBaseline(series) {
  for (const id of ["openblas", "c-naive"]) if (series[id] && series[id].length) return id;
  return Object.keys(series)[0] || null;
}

function fmtTime(s) {
  if (s >= 1) return s.toPrecision(3) + " s";
  if (s >= 1e-3) return (s * 1e3).toPrecision(3) + " ms";
  if (s >= 1e-6) return (s * 1e6).toPrecision(3) + " µs";
  return (s * 1e9).toPrecision(3) + " ns";
}
function fmtNum(x) {
  if (x >= 1000) return x.toFixed(0);
  if (x >= 100) return x.toFixed(1);
  if (x >= 1) return x.toPrecision(3);
  return x.toPrecision(2);
}
function fmtMetric(metric, v) {
  if (v == null || !isFinite(v)) return "–";
  return metric === "time" ? fmtTime(v) : metric === "gflops" ? fmtNum(v) + " GFLOP/s" : fmtNum(v) + "×";
}
function fmtSize(n) {
  if (n >= 1e6 && n % 1e5 === 0) return n / 1e6 + "M";
  if (n >= 1e3 && n % 1e3 === 0) return n / 1e3 + "k";
  return String(n);
}
/** Log ticks: powers of 10 (and 2, 5 when few decades). */
function logTicks(lo, hi) {
  const ticks = [];
  const e0 = Math.floor(Math.log10(lo)), e1 = Math.ceil(Math.log10(hi));
  const dense = e1 - e0 <= 3;
  for (let e = e0; e <= e1; e++) for (const m of dense ? [1, 2, 5] : [1]) {
    const v = m * 10 ** e;
    if (v >= lo * 0.999 && v <= hi * 1.001) ticks.push(v);
  }
  return ticks;
}

if (typeof module !== "undefined") {
  module.exports = { seriesFor, skippedFor, metricValue, viewsOf, defaultBaseline, fmtTime, fmtMetric, logTicks, IMPLS };
}

/* ---------- application ---------- */
if (typeof document !== "undefined") (function () {
  const $ = (id) => document.getElementById(id);
  const params = new URLSearchParams(location.search);
  // Where the results are: `?results=`, else the `data-results` of the script tag (the website keeps them next to
  // the page), else `../results`, their place in this repository.
  const RESULTS = params.get("results") || document.currentScript?.dataset.results || "../results";
  const state = { index: null, doc: null, hidden: new Set(), sel: {} };
  const docCache = new Map();
  const SVGNS = "http://www.w3.org/2000/svg";

  function el(tag, attrs, parent) {
    const e = document.createElementNS(SVGNS, tag);
    for (const [k, v] of Object.entries(attrs || {})) e.setAttribute(k, v);
    if (parent) parent.appendChild(e);
    return e;
  }
  function cssVar(name) { return getComputedStyle(document.documentElement).getPropertyValue(name).trim(); }
  function fill(sel, options, value) {
    sel.innerHTML = "";
    for (const [v, label] of options) {
      const o = document.createElement("option");
      o.value = v; o.textContent = label; sel.appendChild(o);
    }
    if (options.some(([v]) => v === value)) sel.value = value;
  }

  /* hash <-> state */
  function readHash() {
    const h = new URLSearchParams(location.hash.slice(1));
    state.sel = Object.fromEntries(h.entries());
  }
  function writeHash() {
    const h = new URLSearchParams();
    for (const [k, v] of Object.entries(state.sel)) if (v) h.set(k, v);
    history.replaceState(null, "", "#" + h.toString());
  }

  /** Tiers of the current run: the known ones in IMPLS order, then any the viewer does not know yet (grey, so they still show). */
  function implsOf(doc) {
    const extra = Object.keys(doc.implementations || {}).concat(doc.results.map((r) => r.impl)).filter((id) => !IMPL_INFO[id]);
    for (const id of new Set(extra)) IMPL_INFO[id] = { id, color: "--muted", marker: "cross", dash: "1 2" };
    return IMPLS.concat([...new Set(extra)].map((id) => IMPL_INFO[id]));
  }

  async function loadDoc(file) {
    if (!docCache.has(file)) docCache.set(file, fetch(`${RESULTS}/${file}`, { cache: "no-cache" }).then((r) => { if (!r.ok) throw new Error(file); return r.json(); }));
    return docCache.get(file);
  }

  function machines() {
    const m = new Map();
    for (const r of state.index.runs) {
      if (!m.has(r.machineId)) m.set(r.machineId, []);
      m.get(r.machineId).push(r);
    }
    return m;
  }

  async function refresh(changed) {
    const ms = machines();
    // The machine shown first: the one with double precision on its GPU and cuBLAS (CUDA), when it has results;
    // else the machine of the newest run.
    const DEFAULT_MACHINE = "Intel_R_Core_TM_i7-9750H_CPU_2.60GHz+NVIDIA_CUDA_NVIDIA_GeForce_RTX_2070_with_Max-Q_Design";
    const machineId = ms.has(state.sel.m) ? state.sel.m : ms.has(DEFAULT_MACHINE) ? DEFAULT_MACHINE : [...ms.keys()][0];
    state.sel.m = machineId;
    const runs = ms.get(machineId);
    let run = runs.find((r) => r.file === state.sel.r);
    if (!run || changed === "m") run = runs[0];
    state.sel.r = run.file;
    fill($("machineSel"), [...ms.keys()].map((k) => [k, `${ms.get(k)[0].machine.cpu}${ms.get(k)[0].machine.gpu ? " + " + ms.get(k)[0].machine.gpu : ""}`]), machineId);
    fill($("runSel"), runs.map((r) => [r.file, r.createdAt + (r.tuned ? "" : " (untuned)")]), run.file);
    state.doc = await loadDoc(run.file);
    const doc = state.doc;

    const views = viewsOf(doc);
    const kernels = Object.keys(doc.kernels).filter((k) => views.some((v) => v[0] === k));
    const kernel = kernels.includes(state.sel.k) ? state.sel.k : kernels.includes("gemm") ? "gemm" : kernels[0];
    state.sel.k = kernel;
    fill($("kernelSel"), kernels.map((k) => [k, doc.kernels[k].name]), kernel);
    const layouts = [...new Set(views.filter((v) => v[0] === kernel).map((v) => v[1]))];
    const layout = layouts.includes(state.sel.l) ? state.sel.l : layouts[0];
    state.sel.l = layout;
    fill($("layoutSel"), layouts.map((l) => [l, l]), layout);
    const precs = [...new Set(views.filter((v) => v[0] === kernel && v[1] === layout).map((v) => v[2]))];
    const prec = precs.includes(state.sel.p) ? state.sel.p : precs.includes("f32") ? "f32" : precs[0];
    state.sel.p = prec;
    fill($("precSel"), precs.map((p) => [p, p === "f32" ? "Float32" : "Float64"]), prec);
    const metric = ["time", "gflops", "speedup"].includes(state.sel.metric) ? state.sel.metric : "time";
    state.sel.metric = metric;
    $("metricSel").value = metric;

    const series = seriesFor(doc, kernel, layout, prec);
    const ids = Object.keys(series);
    const base = ids.includes(state.sel.base) ? state.sel.base : defaultBaseline(series);
    state.sel.base = base;
    fill($("baseSel"), ids.map((i) => [i, doc.implementations[i]?.name || i]), base);
    $("baseLabel").style.display = metric === "speedup" ? "" : "none";
    writeHash();
    render(series, skippedFor(doc, kernel, layout, prec));
  }

  function render(series, skipped) {
    const doc = state.doc, { k: kernel, l: layout, p: prec, metric, base } = state.sel;
    const kd = doc.kernels[kernel];
    const batch = kd.batch ? ` Batch of ${kd.batch} matrices per call.` : "";
    $("kernelDesc").textContent = `${kd.description} Work: ${kd.flopsFormula} flops.${batch} Times are medians of ${doc.results[0]?.samples.length ?? "?"} samples.`;

    const badges = $("badges"); badges.innerHTML = "";
    const add = (text, cls) => { const s = document.createElement("span"); s.className = "badge " + (cls || ""); s.textContent = text; badges.appendChild(s); };
    if (doc.tuning.status !== "tuned") add("UNTUNED: autotuner was not run; do not compare or submit", "warn");
    else add(`tuned (${doc.tuning.seconds ?? "?"} s)`);
    const m = doc.machine;
    add(`${m.cpu}, ${m.logicalCores} threads`);
    if (m.opencl?.device) add(`OpenCL: ${m.opencl.device}${m.opencl.fp64 ? "" : " (no fp64)"}`);
    if (m.openblas) add(m.openblas + ", 1 thread (openblas-mt: all cores)");
    if (m.cublas) add(m.cublas);
    add(`Lean: ${doc.environment.lean || "?"}`);
    if (doc.environment.gitDirty) add("dirty tree");

    // legend
    const legend = $("legend"); legend.innerHTML = "";
    const impls = implsOf(doc);
    for (const info of impls) {
      const impl = doc.implementations[info.id];
      const has = !!(series[info.id] && series[info.id].length);
      const lab = document.createElement("label");
      lab.className = has ? "" : "off";
      const cb = document.createElement("input"); cb.type = "checkbox"; cb.disabled = !has;
      cb.checked = has && !state.hidden.has(info.id);
      cb.addEventListener("change", () => { cb.checked ? state.hidden.delete(info.id) : state.hidden.add(info.id); render(series, skipped); });
      const sw = document.createElementNS(SVGNS, "svg"); sw.setAttribute("class", "sw"); sw.setAttribute("viewBox", "0 0 22 10");
      el("line", { x1: 0, x2: 22, y1: 5, y2: 5, stroke: `var(${info.color})`, "stroke-width": 2, "stroke-dasharray": info.dash, opacity: has ? 1 : 0.35 }, sw);
      const t = document.createElement("span");
      let why = "";
      if (!has) why = !impl ? " (not in this run)" : !impl.available ? ` (unavailable: ${impl.reason || "?"})` : !impl.precisions.includes(prec) ? ` (no ${prec})` : " (no data for this view)";
      t.textContent = (impl?.name || info.id) + why;
      lab.append(cb, sw, t); legend.appendChild(lab);
    }

    const visible = impls.filter((i) => series[i.id]?.length && !state.hidden.has(i.id));
    const baseByN = new Map((series[base] || []).map((p) => [p.n, p.median]));
    drawChart(visible, series, metric, baseByN);

    // notes about skipped sizes
    const notes = [];
    for (const [id, bySize] of Object.entries(skipped)) {
      const ns = Object.keys(bySize).map(Number).sort((a, b) => a - b);
      if (!ns.length) continue;
      const reason = bySize[ns[0]];
      if (reason === "unavailable") continue;
      notes.push(`${doc.implementations[id]?.name || id}: skipped n ≥ ${fmtSize(ns[0])} (${reason})`);
    }
    $("notes").textContent = notes.join(" · ");

    drawTable(series, skipped, metric, baseByN);
    drawCode(kernel);
  }

  function drawChart(visible, series, metric, baseByN) {
    const svg = $("chart"); svg.innerHTML = "";
    const W = 900, H = Math.min(520, Math.max(380, 900 * 0.5)), L = 70, R = 24, T = 14, B = 48;
    svg.setAttribute("viewBox", `0 0 ${W} ${H}`);
    const pts = visible.flatMap((i) => series[i.id].map((p) => ({ id: i.id, p, v: metricValue(metric, p, baseByN) })).filter((q) => q.v > 0));
    if (!pts.length) { const t = el("text", { x: W / 2, y: H / 2, "text-anchor": "middle", fill: cssVar("--muted") }, svg); t.textContent = "No series selected"; return; }
    const xs = pts.map((q) => q.p.n), ys = pts.map((q) => q.v);
    let x0 = Math.min(...xs), x1 = Math.max(...xs), y0 = Math.min(...ys), y1 = Math.max(...ys);
    if (x0 === x1) { x0 /= 2; x1 *= 2; }
    if (y0 === y1) { y0 /= 2; y1 *= 2; }
    const ly0 = Math.log10(y0) - 0.15, ly1 = Math.log10(y1) + 0.15, lx0 = Math.log10(x0), lx1 = Math.log10(x1);
    const X = (n) => L + ((Math.log10(n) - lx0) / (lx1 - lx0)) * (W - L - R - 70);
    const Y = (v) => H - B - ((Math.log10(v) - ly0) / (ly1 - ly0)) * (H - T - B);
    const gx = el("g", { class: "grid" }, svg), ax = el("g", { class: "axis" }, svg);
    for (const t of logTicks(10 ** ly0, 10 ** ly1)) {
      el("line", { x1: L, x2: W - R - 70, y1: Y(t), y2: Y(t) }, gx);
      const tx = el("text", { x: L - 8, y: Y(t) + 4, "text-anchor": "end" }, ax); tx.textContent = metric === "time" ? fmtTime(t) : fmtNum(t) + (metric === "speedup" ? "×" : "");
    }
    const sizes = [...new Set(xs)].sort((a, b) => a - b);
    for (const n of sizes) {
      el("line", { x1: X(n), x2: X(n), y1: T, y2: H - B }, gx);
      const tx = el("text", { x: X(n), y: H - B + 16, "text-anchor": "middle" }, ax); tx.textContent = fmtSize(n);
    }
    const xl = el("text", { x: (L + W - R - 70) / 2, y: H - 8, "text-anchor": "middle" }, ax);
    xl.textContent = `size n${state.doc.kernels[state.sel.k].layouts ? "" : ""} (log)`;
    const yl = el("text", { transform: `translate(14 ${(T + H - B) / 2}) rotate(-90)`, "text-anchor": "middle" }, ax);
    yl.textContent = metric === "time" ? "time per call (log)" : metric === "gflops" ? "GFLOP/s (log)" : `speedup vs ${state.doc.implementations[state.sel.base]?.name || state.sel.base} (log)`;
    if (metric === "speedup") el("line", { x1: L, x2: W - R - 70, y1: Y(1), y2: Y(1), stroke: cssVar("--muted"), "stroke-dasharray": "3 3" }, svg);

    const direct = visible.length <= 4;
    for (const info of visible) {
      const color = `var(${info.color})`;
      const q = pts.filter((z) => z.id === info.id);
      if (!q.length) continue;
      el("polyline", { points: q.map((z) => `${X(z.p.n)},${Y(z.v)}`).join(" "), fill: "none", stroke: color, "stroke-width": 2, "stroke-dasharray": info.dash, "stroke-linejoin": "round" }, svg);
      for (const z of q) drawMarker(svg, info.marker, X(z.p.n), Y(z.v), color);
      if (direct) { const last = q[q.length - 1]; const t = el("text", { x: X(last.p.n) + 9, y: Y(last.v) + 4, fill: cssVar("--fg"), "font-size": 11 }, svg); t.textContent = state.doc.implementations[info.id]?.name || info.id; }
    }
    // hover layer
    const cross = el("line", { y1: T, y2: H - B, stroke: cssVar("--muted"), "stroke-width": 1, visibility: "hidden" }, svg);
    const hit = el("rect", { x: L, y: T, width: W - L - R - 70 + 30, height: H - T - B, fill: "transparent" }, svg);
    const tip = $("tip");
    hit.addEventListener("pointermove", (ev) => {
      const r = svg.getBoundingClientRect(), scale = W / r.width;
      const px = (ev.clientX - r.left) * scale;
      const n = sizes.reduce((a, b) => (Math.abs(X(a) - px) < Math.abs(X(b) - px) ? a : b));
      cross.setAttribute("x1", X(n)); cross.setAttribute("x2", X(n)); cross.setAttribute("visibility", "visible");
      const rows = pts.filter((z) => z.p.n === n).sort((a, b) => (metric === "time" ? a.v - b.v : b.v - a.v));
      tip.innerHTML = `<b>n = ${n.toLocaleString()}</b>` + rows.map((z) => {
        const sd = z.p.mean ? ` ± ${(100 * z.p.stddev / z.p.mean).toFixed(1)}%` : "";
        return `<div class="row"><span><span class="sw" style="background:var(${IMPL_INFO[z.id].color})"></span>${state.doc.implementations[z.id]?.name || z.id}</span><span>${fmtMetric(metric, z.v)}${metric === "time" ? sd : ""}</span></div>`;
      }).join("") + `<div class="muted">median of ${rows[0]?.p.samples.length ?? "?"} samples${metric === "time" ? ", ± stddev/mean" : ""}</div>`;
      tip.hidden = false;
      const wrap = $("chartWrap").getBoundingClientRect();
      let left = ev.clientX - wrap.left + 14;
      if (left + tip.offsetWidth > wrap.width) left = ev.clientX - wrap.left - tip.offsetWidth - 14;
      tip.style.left = Math.max(0, left) + "px"; tip.style.top = Math.max(0, ev.clientY - wrap.top - 20) + "px";
    });
    hit.addEventListener("pointerleave", () => { tip.hidden = true; cross.setAttribute("visibility", "hidden"); });
  }

  function drawMarker(svg, kind, x, y, color) {
    const s = 4.5, a = { fill: color, stroke: cssVar("--surface"), "stroke-width": 1.5 };
    if (kind === "circle") el("circle", { cx: x, cy: y, r: s, ...a }, svg);
    else if (kind === "square") el("rect", { x: x - s, y: y - s, width: 2 * s, height: 2 * s, ...a }, svg);
    else if (kind === "triangle") el("polygon", { points: `${x},${y - s - 1} ${x + s + 1},${y + s} ${x - s - 1},${y + s}`, ...a }, svg);
    else if (kind === "diamond") el("polygon", { points: `${x},${y - s - 1} ${x + s + 1},${y} ${x},${y + s + 1} ${x - s - 1},${y}`, ...a }, svg);
    else el("path", { d: `M${x - s},${y} H${x + s} M${x},${y - s} V${y + s}`, stroke: color, "stroke-width": 3, fill: "none" }, svg);
  }

  function drawTable(series, skipped, metric, baseByN) {
    const t = $("table"); t.innerHTML = "";
    const sizes = [...new Set(Object.values(series).flat().map((p) => p.n).concat(Object.values(skipped).flatMap((o) => Object.keys(o).map(Number))))].sort((a, b) => a - b);
    const head = t.createTHead().insertRow();
    head.insertCell().outerHTML = "<th>implementation</th>";
    for (const n of sizes) head.insertCell().outerHTML = `<th>${fmtSize(n)}</th>`;
    const body = t.createTBody();
    for (const info of implsOf(state.doc)) {
      if (!series[info.id]) continue;
      const row = body.insertRow();
      row.insertCell().textContent = state.doc.implementations[info.id]?.name || info.id;
      const byN = new Map(series[info.id].map((p) => [p.n, p]));
      for (const n of sizes) {
        const c = row.insertCell(), p = byN.get(n);
        if (p) { c.textContent = fmtMetric(metric, metricValue(metric, p, baseByN)); c.title = `median ${fmtTime(p.median)}, min ${fmtTime(p.min)}, stddev ${fmtTime(p.stddev)}, ${p.gflops.toPrecision(3)} GFLOP/s`; }
        else { c.textContent = "skipped"; c.className = "skip"; c.title = skipped[info.id]?.[n] || ""; }
      }
    }
  }

  function drawCode(kernel) {
    const impls = Object.entries(state.doc.implementations).filter(([, i]) => i.code && i.code[kernel]);
    const prev = $("codeSel").value;
    fill($("codeSel"), impls.map(([id, i]) => [id, i.name]), prev);
    const id = $("codeSel").value;
    const c = id && state.doc.implementations[id].code[kernel];
    $("codeMeta").textContent = c ? `${c.file}${c.symbol ? " : " + c.symbol : ""}` : "No Lean/C source recorded for this kernel.";
    $("code").textContent = c ? c.text : "";
  }

  /* events */
  for (const [id, key] of [["machineSel", "m"], ["runSel", "r"], ["kernelSel", "k"], ["layoutSel", "l"], ["precSel", "p"], ["metricSel", "metric"], ["baseSel", "base"]]) {
    $(id).addEventListener("change", () => { state.sel[key] = $(id).value; refresh(key); });
  }
  $("codeSel").addEventListener("change", () => drawCode(state.sel.k));
  // The page around the viewer switches the theme. Some colours of the chart are computed, so draw it again.
  new MutationObserver(() => { if (state.doc) refresh(); })
    .observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme"] });
  window.addEventListener("hashchange", () => { readHash(); refresh(); });
  window.addEventListener("resize", () => { $("tip").hidden = true; });

  readHash();
  fetch(`${RESULTS}/index.json`, { cache: "no-cache" }).then((r) => r.json()).then((idx) => {
    state.index = idx;
    if (!idx.runs.length) { $("kernelDesc").textContent = "No results yet."; return; }
    return refresh();
  }).catch((e) => { $("kernelDesc").textContent = "Could not load results: " + e.message; });
})();
