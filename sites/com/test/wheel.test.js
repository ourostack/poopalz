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
