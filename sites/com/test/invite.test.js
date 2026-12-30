import { test } from "node:test";
import assert from "node:assert/strict";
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

test("an invite that lost its code is a broken one", async (t) => {
  t.mock.method(globalThis, "fetch", async () => Response.json({ results: [] }));
  const said = {};
  globalThis.HTMLRewriter = class {
    on(selector, { element }) { element({ setInnerContent: (words) => { said[selector] = words; }, setAttribute() {}, remove: () => { said[selector] = null; }, removeAttribute: (name) => { said[selector] = `no longer ${name}`; } }); return this; }
    transform(page) { return page; }
  };
  t.after(() => { delete globalThis.HTMLRewriter; });
  await worker.fetch(new Request("https://poopalz.com/p"), { ASSETS: { fetch: async () => new Response("the invite page") } });
  assert.equal(said["[data-invite-title]"], BROKEN.title);
  assert.equal(said["[data-invite]"], null);
  assert.equal(said["[data-invite-dead]"], "no longer hidden");
});
