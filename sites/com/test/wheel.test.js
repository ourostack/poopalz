import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

test("what the wheel on the home page sends is the first line the app sends for that kind", () => {
  const app = readFileSync(new URL("../public/app.js", import.meta.url), "utf8");
  const lines = JSON.parse(readFileSync(new URL("../../../Packages/PoopalzCore/Sources/PoopalzCore/Resources/lines.json", import.meta.url)));
  const types = [...app.matchAll(/^ {4}\["[^"]+", "([^"]+)", "([^"]+)"\],$/gm)];
  assert.equal(types.length, 13);
  for (const [, name, line] of types) assert.equal(line, lines[name === "good'ol" ? "goodOl" : name][0], name);
});

test("the wheel on the home page has the app's colours", () => {
  const app = readFileSync(new URL("../public/app.js", import.meta.url), "utf8");
  const show = readFileSync(new URL("../../../Packages/PoopalzCore/Sources/PoopalzCore/Show/ShowFrame.swift", import.meta.url), "utf8");
  const names = [...app.matchAll(/^ {4}\["[^"]+", "([^"]+)", "[^"]+"\],$/gm)].map(([, name]) => (name === "good'ol" ? "goodOl" : name));
  const theirs = names.map((name) => `#${show.match(new RegExp(`case [^:]*\\.${name}\\b[^:]*: Color\\(0x([0-9A-F]{6})\\)`))?.[1].toLowerCase()}`);
  const fills = JSON.parse(app.match(/const FILLS = (\[.*\]);/)[1]);
  assert.deepEqual(fills, theirs, `The app's wheel changed its colours. In sites/com/public/app.js, set FILLS to ${JSON.stringify(theirs)}`);
});
