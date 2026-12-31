// The lines that are only true until an app is out go by themselves once it is, on every page that has one.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import worker from "../src/index.js";

const PAGE = '<p>Free<span data-ouro-until="google-play">, for iPhone</span>.</p><p data-ouro-until="app-store">It installs through TestFlight.</p>';
const src = new URL("../src/pages/", import.meta.url);
const live = readdirSync(src).filter((file) => readFileSync(new URL(file, src), "utf8").includes("data-ouro-until")).map((file) => `/${file.replace(/(index)?\.astro$/, "")}`);

const read = async (t, path, apple, env, agent = "") => {
  t.mock.method(globalThis, "fetch", apple);
  globalThis.HTMLRewriter = class { on() { return this; } transform(page) { return page; } };
  t.after(() => { delete globalThis.HTMLRewriter; });
  return (await worker.fetch(new Request(`https://poopalz.com${path}`, { headers: { "user-agent": agent } }), { ...env, ASSETS: { fetch: async () => new Response(PAGE) } })).text();
};
const notYet = async () => Response.json({ results: [] });
const out = async () => Response.json({ results: [{ trackId: 42, version: "1.0" }] });
const down = async () => { throw new Error("down"); };

test("every page with such a line has it settled", async (t) => {
  assert.ok(live.length >= 3);
  for (const path of live) {
    const before = await read(t, path, notYet);
    assert.match(before, /data-ouro-read>It installs through TestFlight/, path);
    assert.match(before, /data-ouro-read>, for iPhone/, path);
    assert.doesNotMatch(await read(t, path, out), /TestFlight/, path);
    assert.doesNotMatch(await read(t, path, notYet, { PLAY_PACKAGE: "com.poopalz.app" }), /for iPhone/, path);
  }
});

test("while Apple doesn't answer, the page says TestFlight, where /get goes", async (t) => {
  assert.match(await read(t, "/", down), /TestFlight/);
});

test("once Google Play has Poopalz, Android isn't told about TestFlight, and an iPad that says it's a Mac still is", async (t) => {
  const play = { PLAY_PACKAGE: "com.poopalz.app" };
  const android = "Mozilla/5.0 (Linux; Android 16; Pixel 10)";
  for (const path of ["/", "/p/k7qp2xwm"]) {
    for (const apple of [notYet, down]) {
      for (const agent of ["Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X)", "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) Version/26.0 Safari/605.1.15"]) assert.match(await read(t, path, apple, play, agent), /TestFlight/, `${path} ${agent}`);
      assert.doesNotMatch(await read(t, path, apple, play, android), /TestFlight/, path);
    }
    assert.match(await read(t, path, notYet, {}, android), /TestFlight/, path);
  }
});

test("each line about TestFlight says it's for iPhone, because other phones may get Poopalz another way", () => {
  for (const file of ["index.astro", "p.astro"]) {
    const lines = [...readFileSync(new URL(file, src), "utf8").matchAll(/data-ouro-until="app-store">([^<]*)/g)];
    assert.ok(lines.length, file);
    for (const [, words] of lines) assert.match(words, /iPhone/, file);
  }
});
