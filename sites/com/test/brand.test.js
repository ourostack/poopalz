// The /brand guide: every pose file exists, the page links it, the served rig is the repo's rig, and the files are
// up to date with it and stay plain enough for the iOS asset catalog.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { POSES, EXPRESSIONS, palSVG, highFiveSVG } from "../../../brand/rig/rig.js";

const pub = new URL("../public/brand/", import.meta.url);
const rigDir = new URL("../../../brand/rig/", import.meta.url);
const html = readFileSync(new URL("../src/pages/brand.astro", import.meta.url), "utf8");
const expected = [
  ...Object.keys(POSES).filter((k) => k !== "highfive").map((k) => `pal-${k}.svg`),
  "pals-high-five.svg",
  ...Object.keys(EXPRESSIONS).map((k) => `face-${k}.svg`),
];

test("the guide links every pose and face", () => {
  for (const f of expected) assert.ok(html.includes(`/brand/pals/${f}`), f);
});

test("served pose files match brand/rig/svg and the rig", () => {
  const served = readdirSync(new URL("pals/", pub)).sort();
  assert.deepEqual(served, [...expected].sort());
  for (const f of expected) assert.equal(readFileSync(new URL(`pals/${f}`, pub), "utf8"), readFileSync(new URL(`svg/${f}`, rigDir), "utf8"), f);
  assert.equal(readFileSync(new URL("svg/pal-wave.svg", rigDir), "utf8"), palSVG("wave", { id: "wave" }) + "\n");
  assert.equal(readFileSync(new URL("svg/pals-high-five.svg", rigDir), "utf8"), highFiveSVG({ id: "hf", expressionB: "grin" }) + "\n");
});

test("the app's poses match the rig, and their limbs show in dark mode", () => {
  const app = new URL("../../../Poopalz/Resources/Assets.xcassets/", import.meta.url);
  for (const k of Object.keys(POSES)) {
    const [pose, file] = k === "highfive" ? ["PoseHighFive", "pals-high-five.svg"] : [`Pose${k[0].toUpperCase()}${k.slice(1)}`, `pal-${k}.svg`];
    const read = (name) => readFileSync(new URL(`${pose}.imageset/${name}`, app), "utf8");
    assert.equal(read(`${pose}.svg`), readFileSync(new URL(`svg/${file}`, rigDir), "utf8"), pose);
    const night = JSON.parse(read("Contents.json")).images.find((i) => i.appearances?.[0].value === "dark");
    assert.doesNotMatch(read(night.filename), /data-part="(leg|arm|fore)[LR]"[^>]*><path[^>]*#1f140c/, pose);
  }
});

test("the served rig is the repo rig", () => {
  assert.equal(readFileSync(new URL("rig.js", pub), "utf8"), readFileSync(new URL("rig.js", rigDir), "utf8"));
});

test("pose files keep to what CoreSVG draws, with no bitmaps", () => {
  for (const f of expected) {
    const svg = readFileSync(new URL(`pals/${f}`, pub), "utf8");
    assert.doesNotMatch(svg, /<(image|filter|mask|use|text|style|script)\b|data:/, f);
  }
});

test("the guide uses no inline styles or scripts (CSP: style-src and script-src 'self')", () => {
  assert.doesNotMatch(html, /\sstyle="|<style\b|<script(?![^>]*\ssrc=)/);
});

test("the pictures on the guide are the brand's own", () => {
  const own = new URL("../../../brand/original/svg/", import.meta.url), served = readdirSync(new URL("assets/", pub));
  const both = readdirSync(own).filter((f) => served.includes(f));
  assert.ok(both.includes("wheel-ring.svg"));
  for (const f of both) assert.equal(readFileSync(new URL(`assets/${f}`, pub), "utf8"), readFileSync(new URL(f, own), "utf8"), f);
});

test("the guide's wheel has the app's colours: its drawing, its swatches and the codes beside them", () => {
  const read = (path) => readFileSync(new URL(path, import.meta.url), "utf8");
  const fills = JSON.parse(read("../public/app.js").match(/const FILLS = (\[.*\]);/)[1]);
  const all = (text, pattern) => [...text.matchAll(pattern)].map((m) => m[1]);
  assert.deepEqual(all(read("../public/brand/assets/wheel.svg"), /<path [^>]*fill="(#\w{6})"/g), fills);
  assert.deepEqual(all(read("../src/styles/brand-studio.css"), /\.w\d+::before \{ background: (#\w{6})/g), fills);
  assert.deepEqual(all(html, /<li class="w\d+"><code>(#\w{6})<\/code>/g), fills);
});
