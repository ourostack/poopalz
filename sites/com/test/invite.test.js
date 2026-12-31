import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { BROKEN, cardLines } from "../src/invite-words.js";
import { inviter } from "../src/invite.js";
import worker from "../src/index.js";

test("the card uses the name, or the handle when its font can't draw the name", () => {
  assert.equal(cardLines({ name: "Zoë 💩", handle: "zoe" })[0], "Zoë saved you a seat");
  assert.equal(cardLines({ name: "さくら", handle: "sakura" })[0], "@sakura saved you a seat");
  assert.equal(cardLines({ name: "💩", handle: "poo" })[0], "@poo saved you a seat");
});

test("no such code is a broken invite; a database that doesn't answer isn't", async () => {
  const db = (first) => ({ DB: { prepare: () => ({ bind: () => ({ first }) }) } });
  assert.equal(await inviter("k7qp2xwm", db(async () => null)), null);
  assert.equal(await inviter("a b", {}), null);
  assert.equal(await inviter("k7qp2xwm", db(async () => { throw new Error("down"); })), undefined);
});

// The browser asks "has it changed?", and the answer to that has no body, so the page has to be asked for afresh.
test("a pal invite opened a second time shows the page, not a blank one", async (t) => {
  t.mock.method(globalThis, "fetch", async () => Response.json({ results: [] }));
  globalThis.HTMLRewriter = class { on() { return this; } transform(page) { return page; } };
  t.after(() => { delete globalThis.HTMLRewriter; });
  const ASSETS = { fetch: async (request) => (request.headers.get("if-none-match") ? new Response(null, { status: 304 }) : new Response("the invite page")) };
  const page = await worker.fetch(new Request("https://poopalz.com/p/k7qp2xwm", { headers: { "if-none-match": '"a"' } }), { ASSETS });
  assert.equal(page.status, 200);
  assert.equal(await page.text(), "the invite page");
});

/** What a visit changes on the page, by selector: new words, null once it's gone. */
async function changes(t, path, { headers, env } = {}) {
  t.mock.method(globalThis, "fetch", async () => Response.json({ results: [] }));
  const said = {};
  globalThis.HTMLRewriter = class {
    on(selector, { element }) { element({ setInnerContent: (words) => { said[selector] = words; }, setAttribute: (name, value) => { said[selector] = value; }, remove: () => { said[selector] = null; }, removeAttribute: (name) => { said[selector] = `no longer ${name}`; } }); return this; }
    transform(page) { return page; }
  };
  t.after(() => { delete globalThis.HTMLRewriter; });
  const asked = [];
  await worker.fetch(new Request(`https://poopalz.com${path}`, { headers }), { ASSETS: { fetch: async (request) => { asked.push(new URL(request.url).pathname); return new Response("the page"); } }, ...env });
  return { said, asked };
}
const accounts = (first) => ({ DB: { prepare: () => ({ bind: () => ({ first: async () => first }) }) } });
const ANDROID = { "user-agent": "Mozilla/5.0 (Linux; Android 16; Pixel 10) AppleWebKit/537.36 Chrome/143.0 Mobile Safari/537.36" };

test("an invite that lost its code is a broken one", async (t) => {
  const { said } = await changes(t, "/p");
  assert.equal(said["[data-invite-title]"], BROKEN.title);
  assert.equal(said["[data-invite]"], null);
  assert.equal(said["[data-invite-dead]"], "no longer hidden");
  assert.equal(said['meta[property="og:description"]'], BROKEN.words, "the link preview doesn't offer the invite either");
});

for (const path of ["/p/zzzzzzzz", "/p", "/android?invite=zzzzzzzz"]) {
  test(`${path} on Android says the invite is dead, and doesn't promise to keep it`, async (t) => {
    const { said, asked } = await changes(t, path, { headers: ANDROID, env: accounts(null) });
    assert.deepEqual(asked, ["/android"], "the list stays open to them");
    assert.equal(said["[data-android-title]"], BROKEN.title);
    assert.match(said["[data-android-words]"], /ask your pal for a fresh one/);
    assert.equal(said["[data-invite]"], null);
  });
}

test("a pal's working invite on Android keeps its promise", async (t) => {
  const { said } = await changes(t, "/p/k7qp2xwm", { headers: ANDROID, env: accounts({ name: "Dana", handle: "dana" }) });
  assert.match(said["[data-android-words]"], /^Dana \(@dana\) saved you a seat/);
  assert.ok(!("[data-invite]" in said) && !("[data-android-title]" in said));
});

test("the Android page doesn't promise to keep an invite that didn't come with the visit", async (t) => {
  const { said } = await changes(t, "/android", { headers: ANDROID });
  assert.equal(said["[data-invite]"], null);
  assert.ok(!("[data-android-title]" in said));
});

test("the Android page's promises to keep an invite are all ones a dead invite removes", () => {
  const page = readFileSync(new URL("../src/pages/android.astro", import.meta.url), "utf8");
  const left = page.replace(/<(span|div) data-invite>[\s\S]*?<\/\1>/g, "");
  assert.notEqual(left, page);
  assert.doesNotMatch(left, /their invite|invited me/);
});

test("who an invite was texted to leaves the address, with an Android list to go to or without", () => {
  const script = readFileSync(new URL("../public/invite.js", import.meta.url), "utf8");
  for (const listed of [true, false]) {
    let href = "/android?invite=k7qp2xwm", address;
    const link = { getAttribute: () => href, setAttribute: (_, to) => { href = to; } };
    new Function("document", "location", "history", script)(
      { querySelector: (what) => (what === "[data-android]" && listed ? link : null) },
      { hash: "#cGFs", pathname: "/p/k7qp2xwm", search: "" },
      { replaceState: (_state, _title, to) => { address = to; } },
    );
    assert.equal(address, "/p/k7qp2xwm");
    assert.equal(href, listed ? "/android?invite=k7qp2xwm#cGFs" : "/android?invite=k7qp2xwm");
  }
});
