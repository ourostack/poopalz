// The lines that are only true until an app is out go by themselves once it is, on every page that has one.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import worker from "../src/index.js";

const PAGE = '<p>Free<span data-ouro-until="google-play">, for iPhone</span>.</p><p data-ouro-until="app-store">It installs through TestFlight.</p>';
const src = new URL("../src/pages/", import.meta.url);
const live = readdirSync(src).filter((file) => readFileSync(new URL(file, src), "utf8").includes("data-ouro-until")).map((file) => `/${file.replace(/(index)?\.astro$/, "")}`);

const read = async (t, path, apple, env) => {
  t.mock.method(globalThis, "fetch", apple);
  globalThis.HTMLRewriter = class { on() { return this; } transform(page) { return page; } };
  t.after(() => { delete globalThis.HTMLRewriter; });
  return (await worker.fetch(new Request(`https://poopalz.com${path}`), { ...env, ASSETS: { fetch: async () => new Response(PAGE) } })).text();
};
const notYet = async () => Response.json({ results: [] });
const out = async () => Response.json({ results: [{ trackId: 42, version: "1.0" }] });
const down = async () => { throw new Error("down"); };

test("every page with such a line has it settled", async (t) => {
  assert.ok(live.length >= 3);
  for (const path of live) {
    const before = await read(t, path, notYet);
    assert.match(before, /TestFlight/, path);
    assert.match(before, /for iPhone/, path);
    assert.doesNotMatch(before, /data-ouro-until/, path);
    assert.doesNotMatch(await read(t, path, out), /TestFlight/, path);
    assert.doesNotMatch(await read(t, path, notYet, { PLAY_PACKAGE: "com.poopalz.app" }), /for iPhone/, path);
  }
});

test("while Apple doesn't answer, the page says TestFlight, where /get goes", async (t) => {
  assert.match(await read(t, "/", down), /TestFlight/);
});
