import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

test("the privacy pages are found on poopalz.com, with a slash at the end or without", () => {
  // Cloudflare matches each line exactly, so both forms need one.
  const lines = readFileSync(new URL("../public/_redirects", import.meta.url), "utf8").trim().split("\n");
  for (const page of ["/privacy", "/health-privacy"])
    for (const from of [page, `${page}/`]) assert.ok(lines.includes(`${from} https://poopalz.org${page} 301`), from);
});
