// package.json's "overrides" give svgo (which astro brings in) newer majors of css-select, css-what and domutils than
// it asks for, because the versions it asks for have security holes (#476).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { optimize } from "svgo";

const read = (path) => JSON.parse(readFileSync(new URL(`../../${path}`, import.meta.url), "utf8"));

test("svgo still finds what a style is for", () => {
  const { data } = optimize('<svg xmlns="http://www.w3.org/2000/svg"><style>g > .a:not([id]){fill:red}</style><g><path class="a" d="M0 0h9v9z"/></g><path class="a" d="M0 0h5v5z"/></svg>', {
    plugins: [{ name: "inlineStyles", params: { onlyMatchedOnce: true } }],
  });
  assert.equal(data, '<svg xmlns="http://www.w3.org/2000/svg"><g><path d="M0 0h9v9z" style="fill:red"/></g><path class="a" d="M0 0h5v5z"/></svg>');
});

test("the overrides go once svgo asks for the fixed versions itself", () => {
  const asks = read("node_modules/svgo/package.json").dependencies;
  const major = (name) => Number(/\d+/.exec(asks[name] ?? "")?.[0] ?? Infinity);
  assert.ok(major("css-select") < 7 || major("css-what") < 8,
    'svgo now asks for the fixed versions. Take "overrides" out of sites/package.json, run npm install there, and delete this file.');
});
