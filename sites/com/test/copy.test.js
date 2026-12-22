// Words we don't use, anywhere someone reads them. The Ouro check only opens the sites, so this also reads the app, the
// API's pushes and emails, and the App Store listing.
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";

const root = new URL("../../../", import.meta.url);
/** People are pals and the app is Poopalz. Nobody is a "poop pal", and "to poopal" isn't a verb. */
const NOT_OURS = /\bpoo(p[- ]?)?pal(s|ed|ing)?\b/i;

test("nobody is called a poop pal", () => {
  const files = execFileSync("git", ["ls-files", "Poopalz", "PoopalzWidgets", "Packages", "api/src", "sites/com", "sites/org", "distribution"], { cwd: root, encoding: "utf8" })
    .split("\n").filter((file) => /\.(swift|js|ts|html|json)$/.test(file) && !file.includes("/test/"));
  for (const part of ["Poopalz/", "api/src/", "sites/com/src/", "sites/com/public/", "sites/org/public/", "distribution/app-store.json"]) {
    assert.ok(files.some((file) => file.startsWith(part)), `${part} should be read`);
  }
  const found = files.flatMap((file) => readFileSync(new URL(file, root), "utf8").split("\n").flatMap((line, i) => (NOT_OURS.test(line) ? [`${file}:${i + 1} ${line.trim()}`] : [])));
  assert.deepEqual(found, []);
});
