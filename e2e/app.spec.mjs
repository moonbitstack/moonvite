import fs from "node:fs";
import path from "node:path";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { expect, test } from "@playwright/test";
import { PlaywrightAgent } from "@midscene/web/playwright";

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, "..");
const DOCS = path.join(ROOT, "docs");
const ENGINE = path.join(DOCS, "engine", "moonvite.js");
const CACHE_DIR = path.join(HERE, "cache");
const ORIGIN = "http://moonstack.local";

const MIME = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".mjs": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".svg": "image/svg+xml",
  ".json": "application/json; charset=utf-8",
  ".txt": "text/plain; charset=utf-8",
  ".wasm": "application/wasm",
  ".png": "image/png",
  ".jpg": "image/jpeg",
};

function ensureEngine() {
  if (fs.existsSync(ENGINE) && fs.statSync(ENGINE).size > 0) return;
  const targetArgs = process.env.LOCAL_TARGET_DIR ? ["--target-dir", process.env.LOCAL_TARGET_DIR] : [];
  execFileSync("moon", ["build", "--target", "js", "--release", ...targetArgs, "src/examples/browser"], {
    cwd: ROOT,
    stdio: "inherit",
  });
  const base = process.env.LOCAL_TARGET_DIR || path.join(ROOT, "_build");
  fs.mkdirSync(path.dirname(ENGINE), { recursive: true });
  fs.copyFileSync(
    path.join(base, "js", "release", "build", "examples", "browser", "browser.js"),
    ENGINE
  );
}

async function mountStaticDocs(page) {
  await page.route("https://fonts.googleapis.com/**", (route) =>
    route.fulfill({ status: 200, contentType: "text/css; charset=utf-8", body: "" })
  );
  await page.route("https://fonts.gstatic.com/**", (route) =>
    route.fulfill({ status: 200, contentType: "font/woff2", body: "" })
  );
  await page.route(`${ORIGIN}/**`, async (route) => {
    const u = new URL(route.request().url());
    let rel = decodeURIComponent(u.pathname);
    if (rel === "/") rel = "/index.html";
    const full = path.resolve(DOCS, "." + rel);
    if (!full.startsWith(DOCS) || !fs.existsSync(full) || fs.statSync(full).isDirectory()) {
      await route.fulfill({ status: 404, body: "Not found" });
      return;
    }
    const ext = path.extname(full).toLowerCase();
    await route.fulfill({
      status: 200,
      contentType: MIME[ext] || "application/octet-stream",
      body: fs.readFileSync(full),
    });
  });
}

test("black-box user explores moonvite SVG site, live playground, and 3-tier CLIs", async ({ page }) => {
  ensureEngine();
  fs.mkdirSync(CACHE_DIR, { recursive: true });
  await mountStaticDocs(page);

  const errors = [];
  page.on("pageerror", (e) => errors.push(`pageerror: ${e.message}`));
  page.on("console", (m) => {
    if (m.type() === "error") errors.push(`console.error: ${m.text()}`);
  });

  await page.goto(`${ORIGIN}/index.html`);
  await page.waitForLoadState("networkidle");

  const hasKey = Boolean(process.env.MIDSCENE_MODEL_API_KEY);
  const agent = new PlaywrightAgent(page, {
    cache: {
      id: "moonvite-site",
      cacheDir: CACHE_DIR,
      strategy: hasKey ? "read-write" : "read-only",
    },
    generateReport: false,
    autoPrintReportMsg: false,
  });

  if (hasKey) {
    await agent.aiAssert(
      "The moonvite homepage displays bold Edit. Hash. Reload. typography alongside a lunar scaffold SVG illustration with clear navigation links and no overlapping text"
    );
  }

  // Open display panel and switch to dark mode
  await agent.aiAct('Click the "AUTO" display panel button, then click "DARK"');
  await page.waitForTimeout(250);
  await expect(page.locator("html")).toHaveAttribute("data-theme", "dark");

  // Navigate to live playground and switch target tab to wasm-gc
  await agent.aiAct('Click the "Playground" navigation link');
  await page.waitForURL("**/playground.html");
  await page.waitForLoadState("networkidle");
  await page.waitForTimeout(500);
  await expect(page.locator("#engineBadgeText")).toContainText("ONLINE");
  await page.locator('.target-tab[data-target="wasm-gc"]').scrollIntoViewIfNeeded();
  await page.getByRole("tab", { name: "wasm-gc", exact: true }).click();
  await page.waitForTimeout(300);
  await expect(page.locator('.target-tab[data-target="wasm-gc"]')).toHaveAttribute("aria-selected", "true");
  if (hasKey) {
    await agent.aiAssert(
      'The moonvite playground displays the Lunar project module dependency graph with the "wasm-gc" compile target active and no overlapping text'
    );
  }

  // 390px mobile responsiveness check
  await page.setViewportSize({ width: 390, height: 844 });
  await page.waitForTimeout(200);
  const overflow = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
  expect(overflow).toBeLessThanOrEqual(2);

  // Black-box CLI user check: verify all three exposed binary names work cleanly
  const modText = fs.readFileSync(path.join(ROOT, "moon.mod"), "utf-8");
  const modVersion = modText.match(/^version\s*=\s*"([^"]+)"/m)?.[1];
  expect(modVersion).toBeTruthy();
  const targetArgs = process.env.LOCAL_TARGET_DIR ? ["--target-dir", process.env.LOCAL_TARGET_DIR] : [];
  for (const bin of ["moonvite", "mvite", "mvt"]) {
    const help = execFileSync("moon", ["run", `src/cmd/${bin}`, "--target", "native", ...targetArgs, "--", "--help"], {
      cwd: ROOT,
      encoding: "utf-8",
    });
    expect(help.toLowerCase()).toContain(bin);
    const ver = execFileSync("moon", ["run", `src/cmd/${bin}`, "--target", "native", ...targetArgs, "--", "--version"], {
      cwd: ROOT,
      encoding: "utf-8",
    }).trim();
    expect(ver).toBe(modVersion);
  }

  expect(errors).toEqual([]);
});
