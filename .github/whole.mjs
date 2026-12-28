// Every page of both sites from top to bottom, phone and laptop, light and dark. A probe's script, never merged.
import { mkdirSync } from "node:fs"; import { chromium, webkit } from "playwright";
const [site, ...pages] = process.argv.slice(2); mkdirSync("out", { recursive: true });
for (const [d, engine, w, h] of [["phone", webkit, 390, 844], ["laptop", chromium, 1440, 900]]) { const b = await engine.launch();
  for (const p of pages) for (const look of ["light", "dark"]) {
    const phone = d === "phone", c = await b.newContext({ viewport: { width: w, height: h }, deviceScaleFactor: phone ? 2 : 1, colorScheme: look, reducedMotion: "reduce", isMobile: phone, hasTouch: phone }), g = await c.newPage();
    await g.goto("http://127.0.0.1:8787" + p); await g.waitForTimeout(500);
    await g.evaluate(async () => { for (let y = 0; y < document.body.scrollHeight; y += 600) { scrollTo(0, y); await new Promise((r) => setTimeout(r, 80)); } scrollTo(0, 0); });
    await g.screenshot({ path: `out/${site}-${p.replaceAll("/", "") || "home"}-${d}-${look}.png`, fullPage: true }); await c.close(); }
  await b.close(); }
