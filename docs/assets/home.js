/* Homepage live SVG HMR pipeline blueprint for moonvite.
   Calls the compiled MoonBit engine (docs/engine/moonvite.js) directly and
   updates SVG text nodes and shard state classes without innerHTML. */

const svg = document.getElementById("svgHmrLoop");
if (svg) {
  const txtVersion = document.getElementById("hmrSvgVer");
  const txtFile = document.getElementById("hmrSvgFile");
  const txtHash = document.getElementById("hmrSvgHash");
  const txtKind = document.getElementById("hmrSvgKind");
  const txtHex = document.getElementById("hmrSvgHex");
  const txtBytes = document.getElementById("hmrSvgBytes");
  const fileNodes = Array.from(svg.querySelectorAll("[data-hmr-file]"));
  const stageNodes = Array.from(svg.querySelectorAll("[data-hmr-stage]"));

  const SNIPPETS = {
    ui: [
      'pub fn render -> String {\n  let label = @format.tag("hero")\n  label + ":" + @theme.palette()\n}\n',
      'pub fn render -> String {\n  let label = @format.tag("shard")\n  label + ":" + @theme.palette()\n}\n',
      'pub fn render -> String {\n  let label = @format.tag("panel")\n  label + ":" + @theme.palette()\n}\n',
    ],
    theme: [
      'pub fn palette -> String {\n  "coral-lime"\n}\n',
      'pub fn palette -> String {\n  "blueprint-ink"\n}\n',
      'pub fn palette -> String {\n  "lunar-paper"\n}\n',
    ],
    main: [
      'fn main {\n  let line = @app.boot()\n  println(line + " #1")\n}\n',
      'fn main {\n  let line = @app.boot()\n  println(line + " #2")\n}\n',
    ],
  };

  let engine = null;
  let counters = { ui: 0, theme: 0, main: 0 };
  let pulseTimer = 0;

  function setText(el, val) {
    if (el) el.textContent = String(val);
  }

  function highlightStage(idx) {
    stageNodes.forEach((node, i) => {
      node.classList.toggle("is-lit", i === idx);
      node.classList.toggle("is-done", i < idx);
    });
  }

  function animatePipeline() {
    if (pulseTimer) window.clearInterval(pulseTimer);
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
      stageNodes.forEach((n) => n.classList.add("is-lit"));
      return;
    }
    let step = 0;
    highlightStage(step);
    pulseTimer = window.setInterval(() => {
      step += 1;
      if (step >= stageNodes.length) {
        window.clearInterval(pulseTimer);
        pulseTimer = 0;
        stageNodes.forEach((n) => {
          n.classList.remove("is-lit");
          n.classList.add("is-done");
        });
        return;
      }
      highlightStage(step);
    }, 110);
  }

  function paintState(raw, touchedId) {
    let data = null;
    try {
      data = JSON.parse(raw);
    } catch {
      return;
    }
    setText(txtVersion, "v" + data.version);
    const mods = (data.graph && data.graph.modules) || [];
    const targetMod = mods.find((m) => m.id === touchedId) || mods[0];
    if (targetMod) {
      setText(txtFile, targetMod.path);
      setText(txtHash, targetMod.hash);
    }
    fileNodes.forEach((node) => {
      const id = node.getAttribute("data-hmr-file");
      const m = mods.find((x) => x.id === id);
      node.classList.toggle("is-active", id === touchedId);
      const hEl = svg.querySelector('[data-file-hash="' + id + '"]');
      if (hEl && m) hEl.textContent = m.hash;
    });
    const ev = (data.events && data.events[0]) || null;
    if (ev) {
      setText(txtKind, ev.kind.toUpperCase());
      const hex = String(ev.frame_hex || "");
      setText(txtHex, hex.length > 22 ? hex.slice(0, 22) + "..." : hex);
      setText(txtBytes, ev.frame_bytes + " B WS FRAME");
    } else {
      setText(txtKind, "BOOT READY");
      setText(txtHex, "81 ... (click a file shard)");
      setText(txtBytes, "0 B PENDING");
    }
    animatePipeline();
  }

  function triggerEdit(id) {
    if (!engine) return;
    const list = SNIPPETS[id] || SNIPPETS.ui;
    const idx = counters[id] % list.length;
    counters[id] += 1;
    const res = engine.mvite_edit(id, list[idx]);
    paintState(res, id);
  }

  fileNodes.forEach((node) => {
    node.addEventListener("click", () => {
      triggerEdit(node.getAttribute("data-hmr-file") || "ui");
    });
    node.addEventListener("keydown", (ev) => {
      if (ev.key === "Enter" || ev.key === " ") {
        ev.preventDefault();
        triggerEdit(node.getAttribute("data-hmr-file") || "ui");
      }
    });
  });

  import("../engine/moonvite.js")
    .then((mod) => {
      engine = mod;
      const boot = mod.mvite_boot("");
      paintState(boot, "ui");
    })
    .catch(() => {
      setText(txtKind, "BUILD ENGINE FIRST");
    });
}
