import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";

const sites = { com: new URL("../src/pages/", import.meta.url), org: new URL("../../org/src/pages/", import.meta.url) };
const read = (site, file) => readFileSync(new URL(file, sites[site]), "utf8");
const pages = Object.keys(sites).flatMap((site) => readdirSync(sites[site], { recursive: true })
  .filter((file) => file.endsWith(".astro")).map((file) => [site, file]));

test("each question sits in one box with its answer, so no width puts them in different columns", () => {
  const lists = pages.flatMap((page) => [...read(...page).matchAll(/<dl class="faq">([\s\S]*?)<\/dl>/g)].map((m) => [page.join("/"), m[1]]));
  assert.ok(lists.length);
  for (const [page, list] of lists) assert.match(list, /^(\s*<div[^>]*><dt>((?!<d[td]>)[\s\S])*<\/dt>\s*<dd>((?!<d[td]>)[\s\S])*<\/dd><\/div>)+\s*$/, page);
});
