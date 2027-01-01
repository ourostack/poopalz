import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import { Script } from "node:vm";
import worker from "../src/index.js";
// The list itself is tested in ourostack/get-the-app. These go through the Worker, against the API's real table.
import { contactFragment, tellEveryone, Unreachable } from "get-the-app";

/** The real table, from the API's migrations, behind the part of D1 the list uses. */
function database() {
  const sql = new DatabaseSync(":memory:");
  const dir = new URL("../../../api/migrations/", import.meta.url);
  for (const file of readdirSync(dir).sort()) sql.exec(readFileSync(new URL(file, dir), "utf8"));
  const bound = (text, values) => ({
    run: async () => ({ meta: { changes: Number(sql.prepare(text).run(...values).changes) } }),
    all: async () => ({ results: sql.prepare(text).all(...values) }),
    first: async () => sql.prepare(text).get(...values) ?? null,
  });
  return { prepare: (text) => ({ ...bound(text, []), bind: (...values) => bound(text, values) }), rows: () => sql.prepare("SELECT contact, invite_code, told_at FROM waitlist ORDER BY contact").all().map((r) => ({ ...r })) };
}
const post = (body) => new Request("https://poopalz.com/api/waitlist", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body) });
const row = (contact, invite_code = null, told_at = null) => ({ contact, invite_code, told_at });

test("signing up again changes nothing, and a later invite is kept if there was none", async () => {
  const DB = database();
  await DB.prepare("INSERT INTO accounts (id, name, handle, token_hash, invite_code, created_at) VALUES ('a', 'Ari', 'ari', 't', 'poopal1', '2026-01-01')").run();
  await DB.prepare("INSERT INTO invites (code, account_id, created_at) VALUES ('k7qp2xwm', 'a', '2026-01-01')").run();
  const opened = [];
  const send = async (body) => (await worker.fetch(post(body), { DB, INVITES: { opened: async (code) => { opened.push(code); } } })).json();
  const first = await send({ contact: "+1 415 555 0123" });
  assert.match(first.message, /text \+14155550123 once/);
  assert.deepEqual(await send({ contact: "+14155550123", invite: "K7QP2XWM" }), first);
  await send({ contact: "+14155550123", invite: "other123" });
  assert.match((await send({ contact: "Pal@Example.com" })).message, /email pal@example\.com once/);
  assert.deepEqual(DB.rows(), [row("+14155550123", "k7qp2xwm"), row("pal@example.com")]);
  assert.deepEqual(opened, ["k7qp2xwm", "other123"], "their pal hears it was opened");
  assert.equal((await worker.fetch(post({ contact: "nope" }), { DB })).status, 400);
});

test("a number we can't text is turned away, and the person is told to use their email", async () => {
  const DB = database();
  // Britain, then the Dominican Republic and Jamaica, which start with +1 as well.
  for (const contact of ["+44 20 7946 0123", "+1 809 555 0123", "(876) 555-0123"]) {
    const answer = await worker.fetch(post({ contact }), { DB });
    assert.equal(answer.status, 400, contact);
    assert.match((await answer.json()).message, /only text US and Canadian numbers.*use your email/);
  }
  assert.deepEqual(DB.rows(), []);
});

test("nobody hears before the app is on Google Play; then each person hears once and is forgotten", async () => {
  const DB = database();
  const mail = [];
  const env = { DB, EMAIL_FROM: "support@poopalz.com", EMAIL: { send: async (m) => { mail.push(m); } } };
  await DB.prepare("INSERT INTO accounts (id, token_hash, name, handle, invite_code, created_at) VALUES ('u1', 'h', 'Ari', 'ari', 'k7qp2xwm', 'now')").run();
  for (const [contact, invite] of [["a@example.com", "k7qp2xwm"], ["b@example.com"], ["c@example.com", "leftpoop"], ["+14155550123"]]) await worker.fetch(post({ contact, invite }), env);
  await worker.scheduled({}, env);
  assert.equal(mail.length, 0);
  const live = { ...env, PLAY_PACKAGE: "com.poopalz.app" };
  await worker.scheduled({}, live);
  await worker.scheduled({}, live);
  assert.deepEqual(mail.map((m) => m.to).sort(), ["a@example.com", "b@example.com", "c@example.com"]);
  assert.match(mail.find((m) => m.to === "c@example.com").text, /poopalz\.com\/get\n/, "that pal has left");
  assert.match(mail.find((m) => m.to === "a@example.com").text, /poopalz\.com\/p\/k7qp2xwm\n/);
  assert.match(mail.find((m) => m.to === "b@example.com").text, /poopalz\.com\/get\n/);
  assert.deepEqual(DB.rows(), [row("+14155550123")], "the phone waits until something can text it");
});

test("nobody is told twice, and nobody is kept after their message", async () => {
  const DB = database();
  const put = (contact) => worker.fetch(post({ contact }), { DB });
  const fail = (err) => ({ email: async () => { throw err; } });
  await put("a@example.com");
  await tellEveryone(DB, fail(Object.assign(new Error(), { code: "E_RATE_LIMIT_EXCEEDED" })));
  assert.deepEqual(DB.rows(), [row("a@example.com")], "turned down: they wait for the next run");
  await tellEveryone(DB, fail(new Unreachable()));
  assert.deepEqual(DB.rows(), [], "nobody there: no use trying again");
  await put("b@example.com");
  await tellEveryone(DB, fail(new Error("connection lost")));
  const told = [];
  const works = { email: async (to) => { told.push(to); } };
  await tellEveryone(DB, works);
  assert.deepEqual(told, [], "it may have gone out");
  assert.equal(DB.rows().length, 1);
  await DB.prepare("UPDATE waitlist SET told_at = '2026-01-01'").run();
  await tellEveryone(DB, works);
  assert.deepEqual([told, DB.rows()], [[], []], "a day later the address goes too");
});

test("the page reads the contact after an invite link's # with the module the site serves", async () => {
  const res = await worker.fetch(new Request("https://poopalz.com/contact.js"), {});
  assert.match(res.headers.get("content-type"), /^text\/javascript/);
  const { takeContact } = await import(`data:text/javascript,${encodeURIComponent(await res.text())}`);
  const address = new URL(`https://poopalz.com/p/k7qp2xwm#${contactFragment("+14155550123")}`);
  assert.equal(takeContact(address, { replaceState: (_data, _unused, to) => { address.href = new URL(to, address).href; } }), "+14155550123");
  assert.equal(address.href, "https://poopalz.com/p/k7qp2xwm", "and it leaves the address, so passing the page on won't share it");
  const page = readFileSync(new URL("../public/app.js", import.meta.url), "utf8");
  assert.match(page, /import\("\/contact\.js"\)/);
  // One name declared twice stops the whole script, on every page.
  assert.doesNotThrow(() => new Script(page), "the page's script parses");
});
