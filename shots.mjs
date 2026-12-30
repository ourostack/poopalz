import { chromium, webkit } from "playwright";
const U = "http://127.0.0.1:8787";
import { mkdirSync } from "node:fs"; mkdirSync("out", { recursive: true });
const b = await webkit.launch(), c = await chromium.launch();
for (const [n, w, h] of [["phone", 390, 844], ["small", 375, 667], ["tiny", 320, 640], ["tablet", 820, 1180], ["laptop", 1280, 800], ["wide", 1920, 1080]])
  for (const s of ["light", "dark"]) {
    if (s === "dark" && !["phone", "laptop"].includes(n)) continue;
    const p = await (await (n === "laptop" || n === "wide" ? c : b).newContext({ viewport: { width: w, height: h }, deviceScaleFactor: 2, colorScheme: s })).newPage();
    p.on("pageerror", (e) => console.log("ERROR", n, e.message)); p.on("requestfailed", (r) => console.log("FAILED", r.url()));
    await p.goto(U + "/", { waitUntil: "networkidle" }); await p.waitForTimeout(1200);
    await p.screenshot({ path: `out/first-${n}-${s}.png` });
    const how = p.locator("#how"); await how.scrollIntoViewIfNeeded(); await how.screenshot({ path: `out/wheel-${n}-${s}.png` });
    if (n === "phone" || n === "laptop") {
      await p.locator("[data-wheel-dial]").focus(); for (let i = 0; i < 3; i++) await p.keyboard.press("ArrowRight"); await p.waitForTimeout(1300);
      await p.locator(".wheel .send").click(); await p.waitForTimeout(500); await how.screenshot({ path: `out/sent-${n}-${s}.png` });
    }
  }
await b.close(); await c.close();
