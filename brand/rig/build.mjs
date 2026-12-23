#!/usr/bin/env node
// build.mjs: write every pose and expression of the rigged pal as a standalone SVG, and copy the rig and the
// SVGs into the poopalz.com brand guide and the app's asset catalog. Add --png to also render 3x PNGs (needs Playwright and Google Chrome).
//
//   node brand/rig/build.mjs [--png]

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { POSES, EXPRESSIONS, INK, palSVG, highFiveSVG } from "./rig.js";

const HERE = path.dirname(fileURLToPath(import.meta.url));
const SITE = path.resolve(HERE, "../../sites/com/public/brand");
const APP = path.resolve(HERE, "../../Poopalz/Resources/Assets.xcassets");
const NIGHT = "#d9a272"; // Palette.accent at night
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
// On the app's dark brown his near-black limbs vanish, so there they're caramel. Faces sit on the body and stay as drawn.
const night = (svg) => {
  const open = [];
  return svg.replace(/<(\/?)g\b[^>]*>|<[^>]+>/g, (tag, close) => {
    if (close) open.pop();
    else if (tag.startsWith("<g")) open.push(tag);
    return open.some((g) => g.includes('data-part="face"')) ? tag : tag.replaceAll(INK, NIGHT);
  });
};
for (const k of Object.keys(POSES)) {
  const pose = k === "highfive" ? "PoseHighFive" : `Pose${k[0].toUpperCase()}${k.slice(1)}`;
  const svg = out[k === "highfive" ? "pals-high-five.svg" : `pal-${k}.svg`];
  const dir = path.join(APP, `${pose}.imageset`);
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(path.join(dir, `${pose}.svg`), svg + "\n");
  fs.writeFileSync(path.join(dir, `${pose}-night.svg`), night(svg) + "\n");
  fs.writeFileSync(path.join(dir, "Contents.json"), JSON.stringify({
    images: [
      { filename: `${pose}.svg`, idiom: "universal" },
      { appearances: [{ appearance: "luminosity", value: "dark" }], filename: `${pose}-night.svg`, idiom: "universal" },
    ],
    info: { author: "xcode", version: 1 },
    properties: { "preserves-vector-representation": true },
  }) + "\n");
  console.log(`Poopalz/Resources/Assets.xcassets/${pose}.imageset`);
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
