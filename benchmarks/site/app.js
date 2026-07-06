const indexUrl = "../results/index.json";
const state = {
  index: null,
  documents: new Map(),
  currentDocument: null,
  chart: null,
  tableSort: { key: "mean", direction: "asc" },
  pendingSize: null,
  baselineImplementationId: null,
};

const runSelect = document.querySelector("#runSelect");
const benchmarkSelect = document.querySelector("#benchmarkSelect");
const sizeSelect = document.querySelector("#sizeSelect");
const errorBarsToggle = document.querySelector("#errorBarsToggle");
const baselineStatus = document.querySelector("#baselineStatus");
const baselineSelect = document.querySelector("#baselineSelect");
const clearBaselineButton = document.querySelector("#clearBaselineButton");
const fileInput = document.querySelector("#fileInput");
const benchmarkDescription = document.querySelector("#benchmarkDescription");
const implementationTitle = document.querySelector("#implementationTitle");
const implementationMeta = document.querySelector("#implementationMeta");
const implementationCode = document.querySelector("#implementationCode");
const resultsBody = document.querySelector("#resultsBody");
const environmentList = document.querySelector("#environmentList");

async function loadJson(url, opts = {}) {
  const response = await fetch(url, opts);
  if (!response.ok) {
    throw new Error(`Failed to load ${url}: ${response.status}`);
  }
  return response.json();
}

function formatSeconds(value) {
  if (!Number.isFinite(value)) return "";
  if (value < 1e-6) return `${(value * 1e9).toFixed(2)} ns`;
  if (value < 1e-3) return `${(value * 1e6).toFixed(2)} us`;
  if (value < 1) return `${(value * 1e3).toFixed(2)} ms`;
  return `${value.toFixed(3)} s`;
}

function color(index) {
  const colors = ["#83d4ff", "#f7c873", "#9be282", "#f28fb3", "#b49cff", "#67e8d4", "#ff9f7a"];
  return colors[index % colors.length];
}

function implementationsFor(document, benchmarkId) {
  return document.implementations.filter((impl) => impl.benchmarkId === benchmarkId);
}

function resultsFor(document, benchmarkId) {
  return document.results.filter((result) => result.benchmarkId === benchmarkId);
}

function availableSizes(document, benchmarkId) {
  return [...new Set(resultsFor(document, benchmarkId).map((result) => result.inputs.arraySize))].sort((a, b) => a - b);
}

function implementationById(document) {
  return new Map(document.implementations.map((impl) => [impl.id, impl]));
}

function benchmarkName(id) {
  return id
    .split("-")
    .map((part) => part.charAt(0).toUpperCase() + part.slice(1))
    .join(" ");
}

function benchmarkTags(benchmark) {
  return Array.isArray(benchmark?.tags) && benchmark.tags.length ? benchmark.tags : ["untagged"];
}

function appendGroupedBenchmarkOptions(benchmarks) {
  benchmarkSelect.innerHTML = "";
  const groups = new Map();
  for (const benchmark of benchmarks) {
    for (const tag of benchmarkTags(benchmark)) {
      if (!groups.has(tag)) groups.set(tag, []);
      groups.get(tag).push(benchmark);
    }
  }

  for (const [tag, entries] of [...groups.entries()].sort(([a], [b]) => a.localeCompare(b))) {
    const optgroup = window.document.createElement("optgroup");
    optgroup.label = tag;
    for (const benchmark of entries.sort((a, b) => a.name.localeCompare(b.name))) {
      const option = window.document.createElement("option");
      option.value = benchmark.id;
      option.textContent = benchmark.name;
      optgroup.appendChild(option);
    }
    benchmarkSelect.appendChild(optgroup);
  }
}

function readUrlState() {
  const params = new URLSearchParams(window.location.search);
  return {
    benchmark: params.get("benchmark"),
    run: params.get("run"),
    size: params.get("size"),
    sort: params.get("sort"),
    dir: params.get("dir"),
    errors: params.get("errors"),
    baseline: params.get("baseline"),
  };
}

function selectedRunEntry() {
  return (state.index?.runs || []).find((run) => run.file === runSelect.value) || null;
}

function updateUrl() {
  if (!state.index || !benchmarkSelect.value || !runSelect.value) return;
  const params = new URLSearchParams();
  const run = selectedRunEntry();
  params.set("benchmark", benchmarkSelect.value);
  params.set("run", run?.runId || runSelect.value);
  if (sizeSelect.value) params.set("size", sizeSelect.value);
  params.set("sort", state.tableSort.key);
  params.set("dir", state.tableSort.direction);
  params.set("errors", errorBarsToggle.checked ? "1" : "0");
  if (state.baselineImplementationId) params.set("baseline", state.baselineImplementationId);
  const next = `${window.location.pathname}?${params.toString()}`;
  window.history.replaceState(null, "", next);
}

const errorBarsPlugin = {
  id: "numleanperfErrorBars",
  afterDatasetsDraw(chart) {
    if (!errorBarsToggle.checked) return;
    const yScale = chart.scales.y;
    const capWidth = 8;
    const ctx = chart.ctx;
    chart.data.datasets.forEach((dataset, datasetIndex) => {
      const meta = chart.getDatasetMeta(datasetIndex);
      if (meta.hidden) return;
      ctx.save();
      ctx.strokeStyle = dataset.borderColor;
      ctx.globalAlpha = 0.65;
      ctx.lineWidth = 1;
      dataset.data.forEach((point, pointIndex) => {
        const result = point.result;
        if (!result || !Number.isFinite(result.stddev) || result.stddev <= 0) return;
        const element = meta.data[pointIndex];
        if (!element) return;
        const low = Math.max(point.yLow ?? result.mean - result.stddev, yScale.min || 0);
        const high = point.yHigh ?? result.mean + result.stddev;
        if (high <= 0) return;
        const x = element.x;
        const yLow = yScale.getPixelForValue(low);
        const yHigh = yScale.getPixelForValue(high);
        ctx.beginPath();
        ctx.moveTo(x, yHigh);
        ctx.lineTo(x, yLow);
        ctx.moveTo(x - capWidth / 2, yHigh);
        ctx.lineTo(x + capWidth / 2, yHigh);
        ctx.moveTo(x - capWidth / 2, yLow);
        ctx.lineTo(x + capWidth / 2, yLow);
        ctx.stroke();
      });
      ctx.restore();
    });
  },
};

function updateImplementationPanel(document, implId, result) {
  const impl = implementationById(document).get(implId);
  if (!impl) return;
  implementationTitle.textContent = impl.name;
  const timing = result
    ? `n=${result.inputs.arraySize}, mean=${formatSeconds(result.mean)}, stddev=${formatSeconds(result.stddev)}, samples=${result.samples}, batch=${result.batchSize || 1}`
    : `${impl.language}, ${impl.sourceFile}`;
  implementationMeta.textContent = `${impl.id} | ${timing}`;
  implementationCode.textContent = impl.code || "Source code was not embedded in this result file.";
}

function resultKey(result) {
  return String(result.inputs.arraySize);
}

function baselineBySize(allResults) {
  const baselineId = state.baselineImplementationId;
  if (!baselineId) return new Map();
  return new Map(
    allResults
      .filter((result) => result.implementationId === baselineId && result.mean > 0)
      .map((result) => [resultKey(result), result])
  );
}

function isRelativeMode() {
  return Boolean(state.baselineImplementationId);
}

function formatMultiple(value) {
  if (!Number.isFinite(value)) return "";
  return `${value.toFixed(value < 10 ? 2 : 1)}x`;
}

function setBaseline(implId) {
  state.baselineImplementationId = implId || null;
  renderCurrent();
}

function updateBaselineStatus(document) {
  const impl = state.baselineImplementationId ? implementationById(document).get(state.baselineImplementationId) : null;
  baselineStatus.textContent = impl ? `Baseline: ${impl.name}` : "Absolute time";
  baselineSelect.value = impl?.id || "";
  clearBaselineButton.hidden = !impl;
}

function updateBaselineOptions(document, benchmarkId) {
  const current = state.baselineImplementationId;
  baselineSelect.innerHTML = "";

  const none = window.document.createElement("option");
  none.value = "";
  none.textContent = "Select baseline";
  baselineSelect.appendChild(none);

  for (const impl of implementationsFor(document, benchmarkId)) {
    const option = window.document.createElement("option");
    option.value = impl.id;
    option.textContent = impl.name;
    baselineSelect.appendChild(option);
  }

  baselineSelect.value = current || "";
}

function updateChart(document, benchmarkId) {
  const canvas = window.document.querySelector("#chart");
  const impls = implementationsFor(document, benchmarkId);
  const allResults = resultsFor(document, benchmarkId);
  const baselineResults = baselineBySize(allResults);
  const relativeMode = isRelativeMode();
  const grouped = new Map(impls.map((impl) => [impl.id, []]));
  for (const result of allResults) {
    grouped.get(result.implementationId)?.push(result);
  }

  const datasets = impls.map((impl, index) => {
    const data = (grouped.get(impl.id) || [])
      .slice()
      .sort((a, b) => a.inputs.arraySize - b.inputs.arraySize)
      .map((result) => {
        const baseline = baselineResults.get(resultKey(result));
        const y = baseline ? result.mean / baseline.mean : result.mean;
        const stddev = baseline ? result.stddev / baseline.mean : result.stddev;
        return {
          x: result.inputs.arraySize,
          y,
          yLow: Math.max(y - stddev, 0),
          yHigh: y + stddev,
          result,
          baseline,
        };
      })
      .filter((point) => Number.isFinite(point.y) && point.y > 0);
    return {
      label: state.baselineImplementationId === impl.id ? `${impl.name} (baseline)` : impl.name,
      implementationId: impl.id,
      hidden: false,
      data,
      borderColor: color(index),
      backgroundColor: color(index),
      tension: 0.18,
    };
  });
  const yScaleType = relativeMode ? "linear" : (allResults.some((result) => result.mean <= 0) ? "linear" : "logarithmic");

  if (state.chart) {
    state.chart.destroy();
  }

  state.chart = new Chart(canvas, {
    type: "line",
    data: { datasets },
    plugins: [errorBarsPlugin],
    options: {
      responsive: true,
      maintainAspectRatio: false,
      animation: false,
      animations: false,
      transitions: {
        active: { animation: { duration: 0 } },
        resize: { animation: { duration: 0 } },
        show: { animation: { duration: 0 } },
        hide: { animation: { duration: 0 } },
      },
      parsing: false,
      interaction: { mode: "nearest", intersect: false },
      scales: {
        x: {
          type: "logarithmic",
          title: { display: true, text: "Array size" },
          grid: { color: "#30384a" },
          ticks: { color: "#99a4b8" },
        },
        y: {
          type: yScaleType,
          title: { display: true, text: relativeMode ? "Relative time vs baseline" : "Mean time" },
          grid: { color: "#30384a" },
          ticks: { color: "#99a4b8", callback: (value) => relativeMode ? formatMultiple(Number(value)) : formatSeconds(Number(value)) },
        },
      },
      plugins: {
        legend: {
          labels: { color: "#edf1f7" },
          onHover: (_event, item) => updateImplementationPanel(document, impls[item.datasetIndex].id),
        },
        tooltip: {
          callbacks: {
            label: (context) => {
              const point = context.raw;
              if (relativeMode) {
                return `${context.dataset.label}: ${formatMultiple(point.y)} (${formatSeconds(point.result.mean)})`;
              }
              return `${context.dataset.label}: ${formatSeconds(point.y)}`;
            },
          },
        },
      },
      onHover: (_event, elements) => {
        if (!elements.length) return;
        const element = elements[0];
        const dataset = datasets[element.datasetIndex];
        const point = dataset.data[element.index];
        const impl = impls[element.datasetIndex];
        updateImplementationPanel(document, impl.id, point.result);
      },
    },
  });
  requestAnimationFrame(() => state.chart?.resize());
}

function updateSizeOptions(document, benchmarkId) {
  const previous = Number(sizeSelect.value);
  const pending = state.pendingSize === null ? null : Number(state.pendingSize);
  const sizes = availableSizes(document, benchmarkId);
  sizeSelect.innerHTML = "";
  for (const size of sizes) {
    const option = window.document.createElement("option");
    option.value = String(size);
    option.textContent = String(size);
    sizeSelect.appendChild(option);
  }
  if (pending !== null && sizes.includes(pending)) {
    sizeSelect.value = String(pending);
    state.pendingSize = null;
  } else if (sizes.includes(previous)) {
    sizeSelect.value = String(previous);
  } else if (sizes.length > 0) {
    sizeSelect.value = String(sizes[sizes.length - 1]);
  }
}

function valueForSort(result, impl, key) {
  if (key === "implementation") return impl?.name || result.implementationId;
  if (key === "arraySize") return result.inputs.arraySize;
  return result[key];
}

function updateSortHeaders() {
  for (const button of window.document.querySelectorAll("[data-sort]")) {
    const key = button.dataset.sort;
    const active = key === state.tableSort.key;
    button.classList.toggle("activeSort", active);
    const label = button.textContent.replace(/ [↑↓]$/, "");
    button.textContent = active ? `${label} ${state.tableSort.direction === "asc" ? "↑" : "↓"}` : label;
  }
}

function updateTable(document, benchmarkId) {
  const impls = implementationById(document);
  const selectedSize = Number(sizeSelect.value);
  const rows = resultsFor(document, benchmarkId)
    .filter((result) => result.inputs.arraySize === selectedSize)
    .slice()
    .sort((a, b) => {
      const implA = impls.get(a.implementationId);
      const implB = impls.get(b.implementationId);
      const valueA = valueForSort(a, implA, state.tableSort.key);
      const valueB = valueForSort(b, implB, state.tableSort.key);
      const direction = state.tableSort.direction === "asc" ? 1 : -1;
      if (typeof valueA === "string" || typeof valueB === "string") {
        return direction * String(valueA).localeCompare(String(valueB));
      }
      return direction * ((valueA ?? 0) - (valueB ?? 0));
    });
  updateSortHeaders();
  resultsBody.innerHTML = "";
  for (const result of rows) {
    const impl = impls.get(result.implementationId);
    const row = window.document.createElement("tr");
    row.classList.toggle("baselineRow", result.implementationId === state.baselineImplementationId);
    row.title = "Click to use this implementation as the relative baseline";
    row.innerHTML = `
      <td>${impl?.name || result.implementationId}</td>
      <td>${result.inputs.arraySize}</td>
      <td>${formatSeconds(result.mean)}</td>
      <td>${formatSeconds(result.stddev)}</td>
      <td>${formatSeconds(result.min)}</td>
      <td>${formatSeconds(result.max)}</td>
      <td>${result.samples}</td>
      <td>${result.batchSize || 1}</td>
    `;
    row.addEventListener("mouseenter", () => updateImplementationPanel(document, result.implementationId, result));
    row.addEventListener("click", () => setBaseline(result.implementationId));
    resultsBody.appendChild(row);
  }
}

function updateEnvironment(document) {
  environmentList.innerHTML = "";
  const env = document.environment || {};
  const entries = [
    ["Created", document.createdAt],
    ["OS", env.os],
    ["Kernel", env.kernel],
    ["Machine", env.machine],
    ["CPU", env.cpu],
    ["Logical cores", env.cpuLogicalCores],
    ["Memory", env.memory?.text],
    ["Lean", env.lean],
    ["Lake", env.lake],
    ["C compiler", env.cCompiler],
    ["C flags", env.cFlags],
    ["Git commit", env.gitCommit],
    ["Git dirty", String(env.gitDirty)],
    ["Command", env.command],
  ];
  for (const [key, value] of entries) {
    if (value === undefined || value === null || value === "") continue;
    const dt = window.document.createElement("dt");
    const dd = window.document.createElement("dd");
    dt.textContent = key;
    dd.textContent = value;
    environmentList.append(dt, dd);
  }
}

function updateBenchmarkOptionsFromDocument(document) {
  appendGroupedBenchmarkOptions(document.benchmarks || []);
}

function updateBenchmarkOptionsFromIndex() {
  const benchmarks = [];
  const byId = new Map();
  for (const run of state.index.runs || []) {
    for (const benchmarkId of run.benchmarks || []) {
      if (!byId.has(benchmarkId)) {
        const benchmark = {
          id: benchmarkId,
          name: benchmarkName(benchmarkId),
          tags: run.benchmarkTags?.[benchmarkId] || [],
        };
        byId.set(benchmarkId, benchmark);
        benchmarks.push(benchmark);
      } else if (!byId.get(benchmarkId).tags.length && run.benchmarkTags?.[benchmarkId]?.length) {
        byId.get(benchmarkId).tags = run.benchmarkTags[benchmarkId];
      }
    }
  }
  appendGroupedBenchmarkOptions(benchmarks);
}

function updateRunOptionsForBenchmark(benchmarkId) {
  const previous = runSelect.value;
  runSelect.innerHTML = "";
  for (const run of (state.index?.runs || []).filter((r) => (r.benchmarks || []).includes(benchmarkId))) {
    const option = window.document.createElement("option");
    option.value = run.file;
    option.textContent = run.createdAt;
    runSelect.appendChild(option);
  }
  if (previous && [...runSelect.options].some((o) => o.value === previous)) {
    runSelect.value = previous;
  }
}

function renderCurrent() {
  const document = state.currentDocument;
  if (!document) return;
  let benchmarkId = benchmarkSelect.value || document.benchmarks[0]?.id;
  if (benchmarkId && !document.benchmarks.some((b) => b.id === benchmarkId)) {
    benchmarkId = document.benchmarks[0]?.id;
    if (benchmarkId) benchmarkSelect.value = benchmarkId;
  }
  if (state.baselineImplementationId && !implementationsFor(document, benchmarkId).some((impl) => impl.id === state.baselineImplementationId)) {
    state.baselineImplementationId = null;
  }
  const benchmark = document.benchmarks.find((b) => b.id === benchmarkId);
  if (benchmarkDescription) benchmarkDescription.textContent = benchmark?.description || "";
  updateBaselineOptions(document, benchmarkId);
  updateChart(document, benchmarkId);
  updateSizeOptions(document, benchmarkId);
  updateTable(document, benchmarkId);
  updateEnvironment(document);
  updateBaselineStatus(document);
  const firstImpl = implementationsFor(document, benchmarkId)[0];
  if (firstImpl) updateImplementationPanel(document, firstImpl.id);
  updateUrl();
}

async function loadRun(fileName) {
  if (!state.documents.has(fileName)) {
    state.documents.set(fileName, await loadJson(`../results/${fileName}`));
  }
  state.currentDocument = state.documents.get(fileName);
  renderCurrent();
}

async function initFromIndex() {
  const urlState = readUrlState();
  if (urlState.sort) state.tableSort.key = urlState.sort;
  if (urlState.dir === "asc" || urlState.dir === "desc") state.tableSort.direction = urlState.dir;
  if (urlState.errors === "0") errorBarsToggle.checked = false;
  state.baselineImplementationId = urlState.baseline;
  state.pendingSize = urlState.size;

  state.index = await loadJson(indexUrl, { cache: "no-cache" });
  updateBenchmarkOptionsFromIndex();
  if (urlState.benchmark && [...benchmarkSelect.options].some((option) => option.value === urlState.benchmark)) {
    benchmarkSelect.value = urlState.benchmark;
  }
  updateRunOptionsForBenchmark(benchmarkSelect.value);
  if (urlState.run) {
    const match = (state.index.runs || []).find((run) =>
      run.file === urlState.run || run.runId === urlState.run || run.createdAt === urlState.run
    );
    if (match && [...runSelect.options].some((option) => option.value === match.file)) {
      runSelect.value = match.file;
    }
  }
  if (runSelect.value) {
    await loadRun(runSelect.value);
  }
}

runSelect.addEventListener("change", () => loadRun(runSelect.value));
sizeSelect.addEventListener("change", renderCurrent);
errorBarsToggle.addEventListener("change", () => {
  state.chart?.draw();
  updateUrl();
});
baselineSelect.addEventListener("change", () => setBaseline(baselineSelect.value));
clearBaselineButton.addEventListener("click", () => {
  state.baselineImplementationId = null;
  renderCurrent();
});
for (const button of window.document.querySelectorAll("[data-sort]")) {
  button.addEventListener("click", () => {
    const key = button.dataset.sort;
    if (state.tableSort.key === key) {
      state.tableSort.direction = state.tableSort.direction === "asc" ? "desc" : "asc";
    } else {
      state.tableSort = { key, direction: key === "implementation" ? "asc" : "asc" };
    }
    renderCurrent();
  });
}
benchmarkSelect.addEventListener("change", async () => {
  if (!state.index) { renderCurrent(); return; }
  updateRunOptionsForBenchmark(benchmarkSelect.value);
  if (runSelect.value) {
    await loadRun(runSelect.value);
  } else {
    renderCurrent();
  }
});
fileInput.addEventListener("change", async () => {
  const file = fileInput.files[0];
  if (!file) return;
  const text = await file.text();
  state.currentDocument = JSON.parse(text);
  updateBenchmarkOptionsFromDocument(state.currentDocument);
  renderCurrent();
});

initFromIndex().catch((error) => {
  implementationTitle.textContent = "No indexed results loaded";
  implementationMeta.textContent = `${error.message}. Run benchmarks/run.py, serve benchmarks/site over HTTP, or use Load JSON.`;
});
