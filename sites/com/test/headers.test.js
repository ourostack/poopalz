// Both sites promise no trackers. no-transform stops Cloudflare injecting its Web Analytics beacon (which the CSP
// would block, logging a console error on every load), and interest-cohort is a dead Permissions-Policy feature
// that makes browsers warn.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

for (const site of ["com", "org"]) {
  const headers = readFileSync(new URL(`../../${site}/public/_headers`, import.meta.url), "utf8");
  const all = headers.split(/^\/fonts\/\*$/m)[0];
  test(`poopalz.${site} pages are no-transform`, () => {
    assert.match(all, /^\s+Cache-Control: [^\n]*\bno-transform\b/m);
  });
  test(`poopalz.${site} fonts stay no-transform`, () => {
    assert.match(headers.split(/^\/fonts\/\*$/m)[1], /Cache-Control: [^\n]*\bno-transform\b/);
  });
  test(`poopalz.${site} stylesheets, scripts and drawings can be compressed`, () => {
    for (const path of ["/_astro/*.css", "/*.js", "/*.svg"]) {
      const rule = headers.split(`\n${path}\n`)[1].split(/^\//m)[0];
      assert.match(rule, /! Cache-Control\n\s+Cache-Control: public/);
      assert.doesNotMatch(rule, /no-transform/);
    }
  });
  test(`poopalz.${site} Permissions-Policy has no interest-cohort`, () => {
    assert.doesNotMatch(headers, /interest-cohort/);
  });
}

test("the /p/ share page keeps no-transform", () => {
  assert.match(readFileSync(new URL("../src/index.js", import.meta.url), "utf8"), /no-transform/);
});
