#!/usr/bin/env node
// build.mjs: write every pose and expression of the rigged pal as a standalone SVG, and copy the rig and the
// SVGs into the poopalz.com brand guide. Add --png to also render 3x PNGs (needs Playwright and Google Chrome).
//
//   node brand/rig/build.mjs [--png]

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { POSES, EXPRESSIONS, palSVG, highFiveSVG } from "./rig.js";

const HERE = path.dirname(fileURLToPath(import.meta.url));
const SITE = path.resolve(HERE, "../../sites/com/public/brand");
const out = {};
for (const k of Object.keys(POSES)) if (k !== "highfive") out[`pal-${k}.svg`] = palSVG(k, { id: k });
out["pals-high-five.svg"] = highFiveSVG({ id: "hf", expressionB: "grin" });
for (const k of Object.keys(EXPRESSIONS)) out[`face-${k}.svg`] = palSVG("stand", { id: "f" + k, expression: k });

fs.mkdirSync(path.join(HERE, "svg"), { recursive: true });
fs.mkdirSync(path.join(SITE, "pals"), { recursive: true });
for (const [name, svg] of Object.entries(out)) {
  fs.writeFileSync(path.join(HERE, "svg", name), svg + "\n");
  fs.writeFileSync(path.join(SITE, "pals", name), svg + "\n");
  console.log("svg/" + name);
}
fs.copyFileSync(path.join(HERE, "rig.js"), path.join(SITE, "rig.js"));
console.log("sites/com/public/brand/rig.js");

if (process.argv.includes("--png")) {
  const pw = await import(process.env.PLAYWRIGHT || "playwright").catch(() => import("/opt/homebrew/lib/node_modules/playwright/index.mjs"));
  const browser = await pw.chromium.launch({ executablePath: process.env.CHROME || "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", args: ["--mute-audio"] });
  const page = await browser.newPage({ deviceScaleFactor: 3 });
  fs.mkdirSync(path.join(HERE, "png"), { recursive: true });
  for (const [name, svg] of Object.entries(out)) {
    const [, w, h] = svg.match(/width="([\d.]+)" height="([\d.]+)"/);
    await page.setViewportSize({ width: Math.round(+w), height: Math.round(+h) });
    await page.setContent(`<html><body style="margin:0;background:transparent"><img style="display:block;width:${Math.round(+w)}px;height:${Math.round(+h)}px" src="data:image/svg+xml;base64,${Buffer.from(svg).toString("base64")}"></body></html>`);
    await page.locator("img").evaluate((i) => i.decode());
    const file = path.join(HERE, "png", name.replace(".svg", "@3x.png"));
    await page.screenshot({ path: file, omitBackground: true });
    console.log("png/" + path.basename(file));
  }
  await browser.close();
}
