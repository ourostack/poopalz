import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";

const sites = { com: new URL("../public/", import.meta.url), org: new URL("../../org/public/", import.meta.url) };
const read = (site, file) => readFileSync(new URL(file, sites[site]), "utf8");
const pages = Object.keys(sites).flatMap((site) => readdirSync(sites[site], { recursive: true })
  .filter((file) => file.endsWith(".html") && !file.startsWith("ouro/")).map((file) => [site, file]));

test("both sites share one look", () => {
  const shared = (site) => read(site, "brand.css").match(/\/\* Both sites: [\s\S]*?\/\* End of what both sites share\. \*\//)?.[0];
  assert.ok(shared("com"));
  assert.equal(shared("com"), shared("org"));
});

// An address on its own site is short, so spell each out; the page you're on and which site's name is on the logo do differ.
const whole = (site, html) => html.replace(/href="\//g, `href="https://poopalz.${site}/`).replace(/ aria-current="[^"]*"/g, "");

test("the menu and the footer are the same on both sites, so crossing over never swaps them", () => {
  const menu = ([site, file]) => whole(site, read(site, file).match(/<header[\s\S]*?(<nav[\s\S]*?<\/nav>)/)[1]);
  const footer = ([site, file]) => whole(site, read(site, file).match(/<footer[\s\S]*?<\/footer>/)[0]);
  for (const page of pages) {
    assert.equal(menu(page), menu(pages[0]), page.join("/"));
    assert.equal(footer(page), footer(pages[0]), page.join("/"));
  }
});

test("each question sits in one box with its answer, so no width puts them in different columns", () => {
  const lists = pages.flatMap((page) => [...read(...page).matchAll(/<dl class="faq">([\s\S]*?)<\/dl>/g)].map((m) => [page.join("/"), m[1]]));
  assert.ok(lists.length);
  for (const [page, list] of lists) assert.match(list, /^(\s*<div[^>]*><dt>((?!<d[td]>)[\s\S])*<\/dt>\s*<dd>((?!<d[td]>)[\s\S])*<\/dd><\/div>)+\s*$/, page);
});
