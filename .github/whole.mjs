// Every page of both sites from top to bottom, phone and laptop, light and dark. A probe's script, never merged.
import { mkdirSync } from "node:fs"; import { chromium, webkit } from "playwright";
const [site, ...pages] = process.argv.slice(2); mkdirSync("out", { recursive: true });
for (const [d, engine, w, h] of [["phone", webkit, 390, 844], ["laptop", chromium, 1440, 900], ["small", webkit, 320, 568], ["tablet", webkit, 820, 1180]]) { const b = await engine.launch();
  for (const p of pages) for (const look of ["light", "dark"]) { if (look === "dark" && (d === "small" || d === "tablet")) continue;
    const phone = d !== "laptop", c = await b.newContext({ viewport: { width: w, height: h }, deviceScaleFactor: phone ? 2 : 1, colorScheme: look, reducedMotion: "reduce", isMobile: phone, hasTouch: phone }), g = await c.newPage();
    await g.goto(`https://poopalz.${site}` + p); await g.waitForTimeout(500);
    await g.evaluate(async () => { for (let y = 0; y < document.body.scrollHeight; y += 600) { scrollTo(0, y); await new Promise((r) => setTimeout(r, 80)); } scrollTo(0, 0); });
    const look1 = () => g.evaluate(() => { const f = document.querySelector("footer"), low = [...document.querySelectorAll("body *")].map((e) => [Math.round(e.getBoundingClientRect().bottom + scrollY), e.tagName + "." + e.getAttribute("class")]).sort((a, b) => b[0] - a[0])[0]; return { page: document.documentElement.scrollHeight, foot: Math.round(f.getBoundingClientRect().bottom + scrollY), low, wide: document.documentElement.scrollWidth - innerWidth }; });
    const m = await look1(); if (m.page - m.foot > 1 || m.wide > 0) console.log("CHECK", p, d, look, JSON.stringify(m));
    await g.screenshot({ path: `out/${site}-${p.replaceAll("/", "") || "home"}-${d}-${look}.png`, fullPage: true }); const after = await look1(); if (after.page !== m.page) console.log("MOVED", p, d, look, JSON.stringify([m, after])); await c.close(); }
  await b.close(); }
