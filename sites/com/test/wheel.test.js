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

test("Send on the home page's wheel has the app's colours, by day and by night", () => {
  const read = (path) => readFileSync(new URL(path, import.meta.url), "utf8");
  const palette = read("../../../Poopalz/Design/Palette.swift");
  const button = read("../../../Poopalz/Features/Wheel/PooWheel.swift").split("Button(action: drop)")[1].split(".buttonStyle")[0];
  const [, words] = button.match(/\.foregroundStyle\(Palette\.(\w+)\)/);
  const [, back] = button.match(/\.background\(Palette\.(\w+), in: \.capsule\)/);
  const theirs = Object.fromEntries([["--primary", back], ["--primary-foreground", words]].map(([token, name]) => {
    const [, light, dark] = palette.match(new RegExp(`static let ${name} = dynamic\\(light: 0x([0-9A-F]{6}), dark: 0x([0-9A-F]{6})\\)`));
    return [token, [`#${light}`.toLowerCase(), `#${dark}`.toLowerCase()]];
  }));
  const [day, night] = read("../../shared/styles/brand.css").split("@media (prefers-color-scheme: dark)");
  const site = read("../src/styles/site.css");
  const value = (css, token) => css.match(new RegExp(`${token}: (#[0-9a-f]{6});`))?.[1];
  for (const [token, colours] of Object.entries(theirs)) assert.deepEqual([value(day, token), value(night, token)], colours, `${token} in sites/shared/styles/brand.css isn't what the app's Send button uses`);
  // Send reads the page's colours, so nothing around it on the wheel may set them again.
  assert.match(site, /\.send \.go \{[^}]*background: var\(--primary\);/);
  assert.match(site, /\.wheel \.send \{[^}]*[ ;]color: var\(--primary-foreground\);/);
  for (const [rule] of site.matchAll(/^[^\n{]*\.(?:wheel|send|dial)\b[^{\n]*\{[^}]*\}/gm)) assert.doesNotMatch(rule, /--primary(-foreground)?:/);
});
