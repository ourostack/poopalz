// A font that replaces the text already on screen wraps it differently and moves the page (CI run 51278071219: 0.173 on
// /support). "optional" keeps the text as first drawn when the font is late. Both sites.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

test("a late font never moves either site", () => {
  const css = readFileSync(new URL("../../shared/styles/brand.css", import.meta.url), "utf8");
  const faces = css.match(/@font-face\s*{[^}]*}/g);
  assert.ok(faces?.length);
  for (const face of faces) assert.match(face, /font-display:\s*optional/);
});
