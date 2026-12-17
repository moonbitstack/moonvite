/* Playground glue for moonvite. All hashes, manifests, snapshot diffs,
   invalidation traces and WebSocket frames come from the MoonBit build in
   docs/engine/moonvite.js; this file only renders the JSON it returns. */
const SVG_NS = "http://www.w3.org/2000/svg";

const wideLayout = {
  viewBox: "0 0 920 560",
  nodes: {
    main: { x: 460, y: 72, w: 150, h: 70, rot: -2, flip: false },
    app: { x: 246, y: 188, w: 146, h: 68, rot: 2, flip: true },
    store: { x: 680, y: 188, w: 146, h: 68, rot: -2, flip: false },
    ui: { x: 460, y: 274, w: 154, h: 72, rot: 1, flip: true },
    theme: { x: 202, y: 392, w: 146, h: 68, rot: -2, flip: false },
    format: { x: 460, y: 458, w: 150, h: 68, rot: 2, flip: true },
    tokens: { x: 716, y: 396, w: 146, h: 68, rot: -1, flip: false }
  }
};

const compactLayout = {
  viewBox: "0 0 420 610",
  nodes: {
    main: { x: 210, y: 66, w: 138, h: 66, rot: -1, flip: false },
    app: { x: 112, y: 172, w: 126, h: 62, rot: 1, flip: true },
    store: { x: 310, y: 172, w: 126, h: 62, rot: -1, flip: false },
    ui: { x: 210, y: 282, w: 134, h: 64, rot: 1, flip: false },
    theme: { x: 108, y: 394, w: 126, h: 62, rot: -1, flip: true },
    format: { x: 210, y: 510, w: 132, h: 62, rot: 1, flip: false },
    tokens: { x: 310, y: 404, w: 126, h: 62, rot: -1, flip: true }
  }
};

let engine = null;
let state = null;
let activeModule = "main";
let activeTarget = "js";
let editTimer = null;

const badge = document.getElementById("engineBadge");
const badgeText = document.getElementById("engineBadgeText");
const warning = document.getElementById("engineWarning");
const sessionVersion = document.getElementById("sessionVersion");
const graphSvg = document.getElementById("moduleGraph");
const editor = document.getElementById("sourceEditor");
const editorTitle = document.getElementById("editorTitle");
const editorState = document.getElementById("editorState");
const applyButton = document.getElementById("applyEdit");
const editHint = document.getElementById("editHint");
const resetButton = document.getElementById("resetStudio");
const traceList = document.getElementById("traceList");
const eventJson = document.getElementById("eventJson");
const frameHex = document.getElementById("frameHex");
const frameDecoded = document.getElementById("frameDecoded");
const frameBytes = document.getElementById("frameBytes");
const frameRoundtrip = document.getElementById("frameRoundtrip");
const targetActive = document.getElementById("targetActive");
const targetNote = document.getElementById("targetNote");
const graphSummary = document.getElementById("graphSummary");
const targetCards = Array.from(document.querySelectorAll(".target-ledger"));
const targetTabs = Array.from(document.querySelectorAll(".target-tab"));
const sampleKeys = Array.from(document.querySelectorAll(".sample-key"));
const sampleEdits = Array.from(document.querySelectorAll(".sample-edit"));

function el(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined && text !== null) node.textContent = String(text);
  return node;
}

function clear(node) {
  while (node.firstChild) node.removeChild(node.firstChild);
}

function svgEl(tag, attrs) {
  const node = document.createElementNS(SVG_NS, tag);
  if (attrs) {
    Object.keys(attrs).forEach(function (key) {
      node.setAttribute(key, attrs[key]);
    });
  }
  return node;
}

function layoutFor() {
  return window.innerWidth <= 720 ? compactLayout : wideLayout;
}

function moduleOf(id) {
  if (!state || !state.graph) return null;
  const list = state.graph.modules;
  for (let i = 0; i < list.length; i++) {
    if (list[i].id === id) return list[i];
  }
  return null;
}

function pathOf(id) {
  const mod = moduleOf(id);
  return mod ? mod.path : id;
}

function includes(list, value) {
  return Array.isArray(list) && list.indexOf(value) >= 0;
}

function shardPoints(w, h, flip, grow) {
  const scale = grow || 1;
  const a = (w / 2) * scale;
  const b = (h / 2) * scale;
  const raw = flip
    ? [[-a + 12, -b], [a - 10, -b + 2], [a, -b + 16], [a - 14, b], [-a + 8, b - 2], [-a, -b + 16]]
    : [[-a + 14, -b], [a - 8, -b + 3], [a, -b + 18], [a - 16, b - 2], [-a + 6, b], [-a, -b + 14]];
  return raw.map(function (p) {
    return p[0].toFixed(1) + "," + p[1].toFixed(1);
  }).join(" ");
}

function renderGraph() {
  if (!state) return;
  const layout = layoutFor();
  graphSvg.setAttribute("viewBox", layout.viewBox);
  clear(graphSvg);

  const defs = svgEl("defs");
  const marker = svgEl("marker", {
    id: "graphArrow",
    viewBox: "0 0 10 10",
    refX: "8",
    refY: "5",
    markerWidth: "6.5",
    markerHeight: "6.5",
    orient: "auto-start-reverse"
  });
  const arrow = svgEl("path", { d: "M0 0 L10 5 L0 10 Z" });
  marker.appendChild(arrow);
  defs.appendChild(marker);
  graphSvg.appendChild(defs);

  const edgeLayer = svgEl("g", { class: "edges" });
  const active = state.affected || [];
  const edges = (state.graph && state.graph.edges) || [];
  edges.forEach(function (edge) {
    const from = layout.nodes[edge.from];
    const to = layout.nodes[edge.to];
    if (!from || !to) return;
    const dx = to.x - from.x;
    const dy = to.y - from.y;
    const len = Math.hypot(dx, dy) || 1;
    const ux = dx / len;
    const uy = dy / len;
    const sx = from.x + ux * 54;
    const sy = from.y + uy * 36;
    const tx = to.x - ux * 62;
    const ty = to.y - uy * 42;
    const mx = (sx + tx) / 2 - (ty - sy) * 0.14;
    const my = (sy + ty) / 2 + (tx - sx) * 0.14;
    const live = includes(active, edge.from) && includes(active, edge.to);
    const path = svgEl("path", {
      class: "edge" + (live ? " is-live" : ""),
      d: "M " + sx.toFixed(1) + " " + sy.toFixed(1) + " Q " + mx.toFixed(1) + " " + my.toFixed(1) + " " + tx.toFixed(1) + " " + ty.toFixed(1),
      "marker-end": "url(#graphArrow)"
    });
    edgeLayer.appendChild(path);
  });
  graphSvg.appendChild(edgeLayer);

  const nodeLayer = svgEl("g", { class: "nodes" });
  const modules = state.graph.modules || [];
  modules.forEach(function (mod) {
    const pos = layout.nodes[mod.id];
    if (!pos) return;
    const selected = mod.id === activeModule;
    const group = svgEl("g", {
      class: "node status-" + mod.status + (selected ? " is-selected" : ""),
      transform: "translate(" + pos.x + " " + pos.y + ") rotate(" + pos.rot + ")",
      tabindex: "0",
      role: "button",
      "aria-label": mod.path + ", " + mod.status + ", hash " + mod.hash,
      "data-module": mod.id
    });
    const title = svgEl("title");
    title.textContent = mod.path + " · crc32 " + mod.hash + " · " + mod.bytes + " bytes";
    group.appendChild(title);
    group.appendChild(svgEl("polygon", {
      class: "node-halo",
      points: shardPoints(pos.w, pos.h, pos.flip, 1.16)
    }));
    const shadow = svgEl("polygon", {
      class: "node-shadow",
      points: shardPoints(pos.w, pos.h, pos.flip, 1)
    });
    shadow.setAttribute("transform", "translate(5 6)");
    group.appendChild(shadow);
    group.appendChild(svgEl("polygon", {
      class: "node-shape",
      points: shardPoints(pos.w, pos.h, pos.flip, 1)
    }));
    const name = svgEl("text", {
      class: "node-name",
      x: "0",
      y: "-2",
      "text-anchor": "middle"
    });
    name.textContent = mod.id;
    group.appendChild(name);
    const meta = svgEl("text", {
      class: "node-meta",
      x: "0",
      y: "15",
      "text-anchor": "middle"
    });
    meta.textContent = mod.hash.slice(0, 6) + (mod.accept ? " · HMR" : mod.entry ? " · ENTRY" : "");
    group.appendChild(meta);
    group.addEventListener("click", function () {
      selectModule(mod.id);
    });
    group.addEventListener("keydown", function (ev) {
      if (ev.key === "Enter" || ev.key === " ") {
        ev.preventDefault();
        selectModule(mod.id);
      }
    });
    nodeLayer.appendChild(group);
  });
  graphSvg.appendChild(nodeLayer);

  const statusCounts = {};
  modules.forEach(function (mod) {
    statusCounts[mod.status] = (statusCounts[mod.status] || 0) + 1;
  });
  if (graphSummary) {
    const parts = [];
    ["clean", "dirty", "changed", "boundary", "error"].forEach(function (key) {
      if (statusCounts[key]) parts.push(statusCounts[key] + " " + key);
    });
    graphSummary.textContent = modules.length + " modules · " + parts.join(" · ");
  }
}

function syncEditorFromState() {
  const mod = moduleOf(activeModule);
  if (!mod) return;
  if (document.activeElement !== editor || editor.value !== mod.source) {
    editor.value = mod.source;
  }
  editorTitle.textContent = mod.path;
  editorState.textContent = mod.status;
  editorState.className = "editor-state is-" + mod.status;
}

function renderTrace() {
  clear(traceList);
  const changed = state.changed || [];
  const affected = state.affected || [];
  const boundaries = state.boundaries || [];
  if (state.error_module) {
    const row = el("li");
    row.appendChild(el("span", "trace-tag error", "build error"));
    row.appendChild(el("span", null, state.error_module));
    row.appendChild(el("span", "trace-note", "empty source rejected before emission"));
    traceList.appendChild(row);
  }
  if (!changed.length && !state.error_module) {
    traceList.appendChild(el("li", "trace-note", "No pending change. Edit the source shard and the incremental loop runs here."));
    return;
  }
  changed.forEach(function (id) {
    const row = el("li");
    row.appendChild(el("span", "trace-tag changed", "changed"));
    row.appendChild(el("span", null, pathOf(id)));
    row.appendChild(el("span", "trace-note", "diff_snapshots marked this entry dirty"));
    traceList.appendChild(row);
  });
  affected.forEach(function (id) {
    if (includes(changed, id)) return;
    const mod = moduleOf(id);
    const boundary = includes(boundaries, id);
    const row = el("li");
    row.appendChild(el("span", "trace-tag " + (boundary ? "boundary" : "dirty"), boundary ? "hmr boundary" : "invalidated"));
    row.appendChild(el("span", null, pathOf(id)));
    row.appendChild(el("span", "trace-note", boundary ? (mod && mod.accept ? "accept() stops propagation here" : "boundary reached") : "importer recompiled in order"));
    traceList.appendChild(row);
  });
  const decision = el("li");
  if (state.full_reload) {
    decision.appendChild(el("span", "trace-tag full", "full reload"));
    decision.appendChild(el("span", null, "propagation reached the entry without an accepting boundary"));
  } else if (boundaries.length) {
    decision.appendChild(el("span", "trace-tag boundary", "module update"));
    decision.appendChild(el("span", null, boundaries.map(pathOf).join(", ")));
    decision.appendChild(el("span", "trace-note", "one frame sent over /__mvite_hmr"));
  } else {
    decision.appendChild(el("span", "trace-tag dirty", "no boundary"));
    decision.appendChild(el("span", null, "no module accepts this update"));
  }
  traceList.appendChild(decision);
}

function renderEvents() {
  const events = state.events || [];
  if (!events.length) {
    eventJson.textContent = "No frame yet. Edit a module to emit an HmrEvent.";
    frameHex.textContent = "";
    frameDecoded.textContent = "";
    frameBytes.textContent = "";
    frameRoundtrip.textContent = "";
    frameRoundtrip.className = "frame-state";
    return;
  }
  const ev = events[events.length - 1];
  eventJson.textContent = ev.json;
  frameHex.textContent = ev.frame_hex;
  frameDecoded.textContent = ev.decoded;
  frameBytes.textContent = "· " + ev.frame_bytes + " bytes";
  frameRoundtrip.textContent = ev.roundtrip ? "· match" : "· mismatch";
  frameRoundtrip.className = "frame-state" + (ev.roundtrip ? " is-ok" : "");
}

function renderTargets() {
  const targets = state.targets || [];
  let active = targets[0];
  targets.forEach(function (target) {
    if (target.id === activeTarget) active = target;
  });
  if (active && active.id !== activeTarget) activeTarget = active.id;
  targetTabs.forEach(function (tab) {
    const on = tab.getAttribute("data-target") === activeTarget;
    tab.classList.toggle("is-active", on);
    tab.setAttribute("aria-selected", on ? "true" : "false");
  });
  if (targetActive) targetActive.textContent = "active: " + activeTarget;
  if (targetNote && active) {
    targetNote.textContent = active.flags.join(" ") + " · " + active.note;
  }
  targetCards.forEach(function (card) {
    const id = card.getAttribute("data-target");
    const target = targets.find(function (t) { return t.id === id; });
    card.classList.toggle("is-active", id === activeTarget);
    clear(card);
    if (!target) return;
    card.appendChild(el("h3", null, target.id));
    card.appendChild(el("p", "ledger-note", target.note));
    card.appendChild(el("code", "ledger-flag", target.flags.join(" ")));
    const entry = target.entry || {};
    card.appendChild(el("div", "entry-file", entry.file || "no entry"));
    const dl = el("dl");
    function pair(label, value) {
      dl.appendChild(el("dt", null, label));
      dl.appendChild(el("dd", null, value === undefined || value === null ? "none" : value));
    }
    pair("source", entry.source || "none");
    pair("crc", entry.crc32_hex || "none");
    pair("bytes", entry.bytes === undefined ? "none" : entry.bytes);
    pair("gzip", entry.gzip_bytes === undefined || entry.gzip_bytes === null ? "none" : entry.gzip_bytes);
    pair("files", target.emitted);
    card.appendChild(dl);
  });
}

function renderAll() {
  if (!state) return;
  if (sessionVersion) sessionVersion.textContent = String(state.version);
  renderGraph();
  syncEditorFromState();
  renderTrace();
  renderEvents();
  renderTargets();
  if (editHint) {
    if (state.error_module) {
      editHint.textContent = "The build failed on " + state.error_module + ". Restore a line of source to rebuild.";
    } else if ((state.changed || []).length) {
      editHint.textContent = "Edit applied. Version advanced to " + state.version + "; the trace and frame below were produced by the compiled engine.";
    } else {
      editHint.textContent = "Pick a shard, edit the source, and the engine recomputes hashes, manifests, invalidation and frames.";
    }
  }
}

function selectModule(id) {
  if (!state) return;
  activeModule = id;
  renderGraph();
  syncEditorFromState();
}

function applyEdit(sourceText) {
  if (!engine || !state) return;
  const current = moduleOf(activeModule);
  if (!current) return;
  if (current.source === sourceText) {
    syncEditorFromState();
    return;
  }
  try {
    const next = JSON.parse(engine.mvite_edit(activeModule, sourceText));
    if (next.changed && next.changed.length === 0 && next.events && next.events.length === 0) {
      return;
    }
    state = next;
    renderAll();
  } catch (err) {
    if (warning) {
      warning.hidden = false;
      warning.textContent = "Engine call failed: " + String(err && err.message ? err.message : err);
    }
  }
}

function scheduleEdit() {
  window.clearTimeout(editTimer);
  editTimer = window.setTimeout(function () {
    applyEdit(editor.value);
  }, 240);
}

function probeEdit() {
  if (!state) return;
  const current = moduleOf(activeModule);
  if (!current) return;
  const nextLine = "\n// edit " + (state.version + 1) + "\n";
  editor.value = current.source.replace(/\s*$/, "") + nextLine;
  applyEdit(editor.value);
}

function boot() {
  if (editor) {
    editor.addEventListener("input", scheduleEdit);
  }
  if (applyButton) {
    applyButton.addEventListener("click", function () {
      applyEdit(editor.value);
    });
  }
  if (resetButton) {
    resetButton.addEventListener("click", function () {
      if (!engine) return;
      state = JSON.parse(engine.mvite_boot(""));
      activeModule = "main";
      renderAll();
    });
  }
  sampleEdits.forEach(function (button) {
    button.addEventListener("click", function () {
      const kind = button.getAttribute("data-edit");
      if (kind === "break") {
        editor.value = " ";
      } else {
        probeEdit();
        return;
      }
      applyEdit(editor.value);
    });
  });
  sampleKeys.forEach(function (button) {
    button.addEventListener("click", function () {
      if (!state) return;
      const id = button.getAttribute("data-module");
      if (!id) return;
      selectModule(id);
      probeEdit();
    });
  });
  targetTabs.forEach(function (tab) {
    tab.addEventListener("click", function () {
      const id = tab.getAttribute("data-target");
      if (!id || !state) return;
      activeTarget = id;
      renderTargets();
    });
  });
  let lastCompact = window.innerWidth <= 720;
  window.addEventListener("resize", function () {
    const now = window.innerWidth <= 720;
    if (now !== lastCompact) {
      lastCompact = now;
      renderGraph();
    }
  });

  const moduleUrl = new URL("../engine/moonvite.js", import.meta.url).href;
  import(moduleUrl)
    .then(function (mod) {
      engine = mod;
      state = JSON.parse(mod.mvite_boot(""));
      activeModule = "main";
      if (badge) badge.classList.remove("is-off");
      if (badgeText) badgeText.textContent = "ENGINE ONLINE · JS BUILD";
      if (warning) warning.hidden = true;
      renderAll();
    })
    .catch(function (err) {
      if (badge) badge.classList.add("is-off");
      if (badgeText) badgeText.textContent = "ENGINE OFFLINE";
      if (warning) {
        warning.hidden = false;
        warning.textContent =
          "The compiled MoonBit engine has not been built yet.\n" +
          "Run: moon build --target js --release src/examples/browser\n" +
          "Copy _build/js/release/build/examples/browser/browser.js to docs/engine/moonvite.js.\n" +
          "(" + String(err && err.message ? err.message : err) + ")";
      }
      if (eventJson) eventJson.textContent = "Waiting for docs/engine/moonvite.js";
      if (traceList) {
        clear(traceList);
        traceList.appendChild(el("li", "trace-note", "Engine offline. Build the browser example to wake the graph."));
      }
    });
}

if (document.readyState === "loading") {
  document.addEventListener("DOMContentLoaded", boot);
} else {
  boot();
}
