// The /brand guide: every pose file exists, the page links it, the served rig is the repo's rig, and the files are
// up to date with it and stay plain enough for the iOS asset catalog.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { POSES, EXPRESSIONS, palSVG, highFiveSVG } from "../../../brand/rig/rig.js";

const pub = new URL("../public/brand/", import.meta.url);
const rigDir = new URL("../../../brand/rig/", import.meta.url);
const html = readFileSync(new URL("index.html", pub), "utf8");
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
