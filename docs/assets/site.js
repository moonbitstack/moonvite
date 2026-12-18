/* Shared site behaviour for moonvite: four-state theme with IANA timezone,
   first-visit language detection, custom scrollbar visibility, selection and
   drag guards, copy keys, and the API reference filter. */
(function () {
  "use strict";

  var root = document.documentElement;
  var THEME_KEY = "moonvite-theme";
  var TZ_KEY = "moonvite-tz";
  var LANG_KEY = "moonvite-lang";
  var MODES = ["system", "light", "dark", "scheduled"];
  var media = window.matchMedia("(prefers-color-scheme: dark)");

  function readMode() {
    var m = null;
    try {
      m = sessionStorage.getItem(THEME_KEY);
    } catch (e) {
      m = null;
    }
    return MODES.indexOf(m) >= 0 ? m : "system";
  }

  function localTimezone() {
    try {
      return Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC";
    } catch (e) {
      return "UTC";
    }
  }

  function readTimezone() {
    var tz = null;
    try {
      tz = sessionStorage.getItem(TZ_KEY);
    } catch (e) {
      tz = null;
    }
    return tz || localTimezone();
  }

  function validTimezone(tz) {
    if (!tz || tz.length > 64 || (tz.indexOf("/") < 0 && tz !== "UTC")) {
      return false;
    }
    try {
      new Intl.DateTimeFormat("en-GB", { timeZone: tz }).format(new Date());
      return true;
    } catch (e) {
      return false;
    }
  }

  function hourIn(tz) {
    try {
      var text = new Intl.DateTimeFormat("en-GB", {
        timeZone: tz,
        hour: "2-digit",
        hourCycle: "h23"
      }).format(new Date());
      return parseInt(text, 10);
    } catch (e) {
      return new Date().getHours();
    }
  }

  function isDark(mode) {
    if (mode === "light") return false;
    if (mode === "dark") return true;
    if (mode === "scheduled") {
      var h = hourIn(readTimezone());
      return h < 7 || h >= 19;
    }
    return media.matches;
  }

  function applyLanguage() {
    var preferred = null;
    try {
      preferred = sessionStorage.getItem(LANG_KEY);
    } catch (e) {
      preferred = null;
    }
    if (preferred !== "zh" && preferred !== "en") {
      var first = "";
      if (navigator.languages && navigator.languages.length) {
        first = navigator.languages[0];
      } else if (navigator.language) {
        first = navigator.language;
      }
      var low = String(first || "en").toLowerCase();
      if (low.indexOf("zh") === 0) {
        preferred = "zh";
      } else if (low.indexOf("en") === 0) {
        preferred = "en";
      } else {
        preferred = "en";
      }
      try {
        sessionStorage.setItem(LANG_KEY, preferred);
      } catch (e) {
        /* storage unavailable: the language attribute still applies */
      }
    }
    root.lang = preferred;
    root.dataset.lang = preferred;
  }

  var readout = document.querySelector(".theme-readout");
  var drawer = document.getElementById("themeDrawer");
  var themeOpen = document.getElementById("themeOpen");
  var tzInput = document.getElementById("tzInput");
  var tzMsg = document.getElementById("tzMsg");

  function applyTheme() {
    var mode = readMode();
    var dark = isDark(mode);
    root.dataset.theme = dark ? "dark" : "light";
    root.dataset.themeMode = mode;
    var labels = {
      system: "AUTO",
      light: "LIGHT",
      dark: "DARK",
      scheduled: "SCHED"
    };
    if (readout) {
      readout.textContent = labels[mode];
    }
    if (themeOpen) {
      themeOpen.setAttribute(
        "aria-label",
        "Display panel, current mode " + labels[mode]
      );
    }
    var buttons = document.querySelectorAll(".mode-key");
    for (var i = 0; i < buttons.length; i++) {
      var b = buttons[i];
      b.setAttribute("aria-pressed", b.dataset.mode === mode ? "true" : "false");
    }
    if (tzInput && document.activeElement !== tzInput) {
      tzInput.value = readTimezone();
    }
  }

  function setMode(mode) {
    if (MODES.indexOf(mode) < 0) return;
    try {
      sessionStorage.setItem(THEME_KEY, mode);
    } catch (e) {
      /* storage unavailable: the current page still applies the mode */
    }
    applyTheme();
    updateTimezoneMessage();
  }

  function updateTimezoneMessage() {
    if (!tzMsg || !tzInput) return;
    var value = tzInput.value.trim();
    if (!value) {
      tzMsg.textContent = "";
      tzInput.removeAttribute("aria-invalid");
      return;
    }
    if (!validTimezone(value)) {
      tzMsg.textContent = "Unknown IANA time zone. Try Asia/Tokyo or Europe/Berlin.";
      tzInput.setAttribute("aria-invalid", "true");
      return;
    }
    tzInput.removeAttribute("aria-invalid");
    if (readMode() === "scheduled") {
      var h = hourIn(value);
      var pad = h < 10 ? "0" + h : String(h);
      tzMsg.textContent = "Local clock " + pad + ":00; light from 07:00 to 19:00.";
    } else {
      tzMsg.textContent = "";
    }
  }

  function closeDrawer() {
    if (!drawer || !themeOpen) return;
    drawer.hidden = true;
    themeOpen.setAttribute("aria-expanded", "false");
  }

  function toggleDrawer() {
    if (!drawer || !themeOpen) return;
    var open = drawer.hidden;
    drawer.hidden = !open;
    themeOpen.setAttribute("aria-expanded", open ? "true" : "false");
    if (open) {
      applyTheme();
      updateTimezoneMessage();
    }
  }

  if (themeOpen) {
    themeOpen.addEventListener("click", function (ev) {
      ev.stopPropagation();
      toggleDrawer();
    });
  }

  if (drawer) {
    drawer.addEventListener("click", function (ev) {
      ev.stopPropagation();
    });
    var modeButtons = drawer.querySelectorAll(".mode-key");
    for (var mb = 0; mb < modeButtons.length; mb++) {
      modeButtons[mb].addEventListener("click", function (ev) {
        setMode(ev.currentTarget.dataset.mode || "system");
      });
    }
  }

  if (tzInput) {
    tzInput.addEventListener("change", function () {
      var value = tzInput.value.trim();
      if (!value) {
        try {
          sessionStorage.removeItem(TZ_KEY);
        } catch (e) {
          /* ignore */
        }
        tzInput.value = readTimezone();
        updateTimezoneMessage();
        applyTheme();
        return;
      }
      if (!validTimezone(value)) {
        updateTimezoneMessage();
        return;
      }
      try {
        sessionStorage.setItem(TZ_KEY, value);
      } catch (e) {
        /* ignore */
      }
      applyTheme();
      updateTimezoneMessage();
    });
  }

  var tzChips = document.querySelectorAll(".tz-chip");
  for (var tc = 0; tc < tzChips.length; tc++) {
    tzChips[tc].addEventListener("click", function (ev) {
      if (!tzInput) return;
      tzInput.value = ev.currentTarget.getAttribute("data-tz") || "UTC";
      tzInput.dispatchEvent(new Event("change", { bubbles: true }));
    });
  }

  document.addEventListener("click", function () {
    closeDrawer();
  });

  document.addEventListener("keydown", function (ev) {
    if (ev.key === "Escape") {
      closeDrawer();
    }
  });

  if (media.addEventListener) {
    media.addEventListener("change", function () {
      if (readMode() === "system") {
        applyTheme();
      }
    });
  }

  function markScroll() {
    root.classList.toggle("at-top", (window.scrollY || 0) === 0);
  }

  window.addEventListener("scroll", markScroll, { passive: true });
  window.addEventListener("resize", markScroll, { passive: true });

  /* Non-interactive areas must not start a drag or select the whole page. */
  document.addEventListener(
    "dragstart",
    function (ev) {
      var target = ev.target;
      if (target && target.closest && target.closest("img, svg, canvas, a")) {
        ev.preventDefault();
      }
    },
    true
  );

  document.addEventListener(
    "keydown",
    function (ev) {
      if (ev.key !== "a" && ev.key !== "A") return;
      if (!(ev.ctrlKey || ev.metaKey) || ev.altKey) return;
      var active = document.activeElement;
      var tag = active && active.tagName ? active.tagName.toLowerCase() : "";
      if (tag === "input" || tag === "textarea" || (active && active.isContentEditable)) {
        return;
      }
      var sel = window.getSelection ? window.getSelection() : null;
      var anchor = sel && sel.anchorNode ? sel.anchorNode : null;
      var element = anchor
        ? anchor.nodeType === 1
          ? anchor
          : anchor.parentElement
        : null;
      var pre = element && element.closest ? element.closest("pre") : null;
      ev.preventDefault();
      if (pre && sel) {
        var range = document.createRange();
        range.selectNodeContents(pre);
        sel.removeAllRanges();
        sel.addRange(range);
      }
    },
    true
  );

  function copyText(text) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      return navigator.clipboard.writeText(text);
    }
    var area = document.createElement("textarea");
    area.value = text;
    area.setAttribute("readonly", "");
    area.style.position = "fixed";
    area.style.left = "-9999px";
    document.body.appendChild(area);
    area.select();
    try {
      document.execCommand("copy");
    } catch (e) {
      /* ignore */
    }
    document.body.removeChild(area);
    return Promise.resolve();
  }

  document.addEventListener("click", function (ev) {
    var btn = ev.target && ev.target.closest ? ev.target.closest("[data-copy]") : null;
    if (!btn) return;
    var selector = btn.getAttribute("data-copy");
    var target = selector ? document.querySelector(selector) : null;
    if (!target) return;
    var text = target.textContent || "";
    copyText(text).then(function () {
      var previous = btn.textContent;
      btn.textContent = "Copied";
      window.setTimeout(function () {
        btn.textContent = previous;
      }, 1200);
    });
  });

  /* API reference filter. */
  var filter = document.getElementById("apiFilter");
  if (filter) {
    var items = Array.prototype.slice.call(document.querySelectorAll(".api-item"));
    var count = document.getElementById("apiCount");
    var empty = document.getElementById("apiEmpty");
    var groups = Array.prototype.slice.call(document.querySelectorAll(".api-list"));
    var packages = Array.prototype.slice.call(document.querySelectorAll(".api-package"));
    var sections = Array.prototype.slice.call(document.querySelectorAll(".api-section-label"));
    var applyFilter = function () {
      var query = filter.value.trim().toLowerCase();
      var shown = 0;
      for (var i = 0; i < items.length; i++) {
        var item = items[i];
        var hay = (item.getAttribute("data-search") || "").toLowerCase();
        var match = !query || hay.indexOf(query) >= 0;
        item.hidden = !match;
        if (match) shown += 1;
      }
      for (var g = 0; g < groups.length; g++) {
        var has = false;
        var children = groups[g].querySelectorAll(".api-item");
        for (var c = 0; c < children.length; c++) {
          if (!children[c].hidden) {
            has = true;
            break;
          }
        }
        groups[g].hidden = !has;
      }
      for (var s = 0; s < sections.length; s++) {
        sections[s].hidden = query.length > 0 && !(sections[s].nextElementSibling && !sections[s].nextElementSibling.hidden);
      }
      for (var p = 0; p < packages.length; p++) {
        var any = false;
        var pkgItems = packages[p].querySelectorAll(".api-item");
        for (var k = 0; k < pkgItems.length; k++) {
          if (!pkgItems[k].hidden) {
            any = true;
            break;
          }
        }
        packages[p].hidden = !any;
      }
      if (count) count.textContent = String(shown);
      if (empty) empty.hidden = shown !== 0;
    };
    filter.addEventListener("input", applyFilter);
    applyFilter();
  }

  /* Overlay scrollbar: the page owns the full viewport width, and this thumb
     floats above every layer instead of reserving a native gutter. */
  (function overlayScrollbar() {
    if (!document.body) return;
    var bar = document.createElement("div");
    bar.className = "mv-scrollbar";
    bar.setAttribute("aria-hidden", "true");
    var thumb = document.createElement("div");
    thumb.className = "mv-scrollbar-thumb";
    bar.appendChild(thumb);
    document.body.appendChild(bar);

    var dragging = false;
    var startY = 0;
    var startScroll = 0;
    var hideTimer = 0;

    function metrics() {
      var view = window.innerHeight || 1;
      var total = Math.max(document.documentElement.scrollHeight, view);
      var max = Math.max(1, total - view);
      var h = Math.round((view * view) / total);
      if (h < 40) h = 40;
      if (h > view - 16) h = view - 16;
      var y = window.scrollY || document.documentElement.scrollTop || 0;
      var top = Math.round((y / max) * (view - h));
      return { h: h, top: top, max: max };
    }

    function render() {
      var m = metrics();
      thumb.style.height = m.h + "px";
      thumb.style.transform = "translateY(" + m.top + "px)";
    }

    function wake() {
      render();
      if ((window.scrollY || 0) <= 0) return;
      bar.classList.add("is-active");
      window.clearTimeout(hideTimer);
      hideTimer = window.setTimeout(function () {
        bar.classList.remove("is-active");
      }, 1500);
    }

    window.addEventListener("scroll", wake, { passive: true });
    window.addEventListener("resize", render, { passive: true });
    window.addEventListener("load", render);

    thumb.addEventListener("pointerdown", function (ev) {
      ev.preventDefault();
      dragging = true;
      startY = ev.clientY;
      startScroll = window.scrollY || 0;
      bar.classList.add("is-dragging", "is-active");
      if (thumb.setPointerCapture) {
        try {
          thumb.setPointerCapture(ev.pointerId);
        } catch (e) {
          /* pointer capture is best effort */
        }
      }
    });

    thumb.addEventListener("pointermove", function (ev) {
      if (!dragging) return;
      var m = metrics();
      var view = window.innerHeight || 1;
      var travel = Math.max(1, view - m.h);
      var delta = (ev.clientY - startY) * (m.max / travel);
      window.scrollTo(0, Math.max(0, Math.min(m.max, startScroll + delta)));
    });

    function endDrag() {
      if (!dragging) return;
      dragging = false;
      bar.classList.remove("is-dragging");
      wake();
    }

    thumb.addEventListener("pointerup", endDrag);
    thumb.addEventListener("pointercancel", endDrag);
    bar.addEventListener("pointerenter", function () {
      if ((window.scrollY || 0) > 0) bar.classList.add("is-active");
    });
    bar.addEventListener("pointerleave", function () {
      if (!dragging) bar.classList.remove("is-active");
    });

    if (window.ResizeObserver) {
      try {
        new ResizeObserver(render).observe(document.documentElement);
      } catch (e) {
        /* observer is best effort */
      }
    }
    render();
  })();

  applyLanguage();
  applyTheme();
  updateTimezoneMessage();
  markScroll();
  document.addEventListener("DOMContentLoaded", function () {
    applyTheme();
    updateTimezoneMessage();
    markScroll();
  });
})();
