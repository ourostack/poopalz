// Words we don't use, anywhere someone reads them. The Ouro check only opens the sites, so this also reads the app, the
// API's pushes and emails, and the App Store listing.
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";

const root = new URL("../../../", import.meta.url);
/** People are pals and the app is Poopalz. Nobody is a "poop pal", and "to poopal" isn't a verb. */
const NOT_OURS = /\bpoop[- ]?pal(s|ed|ing)?\b/i;

test("nobody is called a poop pal", () => {
  const files = execFileSync("git", ["ls-files", "Poopalz", "PoopalzWidgets", "Packages", "api/src", "sites/*/src", "sites/*/public", "distribution"], { cwd: root, encoding: "utf8" })
    .split("\n").filter((file) => /\.(swift|js|ts|html|json)$/.test(file));
  assert.ok(files.length > 50, "the app, API and sites should all be read");
  const found = files.flatMap((file) => readFileSync(new URL(file, root), "utf8").split("\n").flatMap((line, i) => (NOT_OURS.test(line) ? [`${file}:${i + 1} ${line.trim()}`] : [])));
  assert.deepEqual(found, []);
});
