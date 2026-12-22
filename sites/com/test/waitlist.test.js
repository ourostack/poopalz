import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import worker from "../src/index.js";
import { readContact, tellEveryone } from "../src/waitlist.js";

/** The real table, from the API's migrations, behind the part of D1 the list uses. */
function database() {
  const sql = new DatabaseSync(":memory:");
  const dir = new URL("../../../api/migrations/", import.meta.url);
  for (const file of readdirSync(dir).filter((f) => f.includes("waitlist")).sort()) sql.exec(readFileSync(new URL(file, dir), "utf8"));
  const bound = (text, values) => ({
    run: async () => ({ meta: { changes: Number(sql.prepare(text).run(...values).changes) } }),
    all: async () => ({ results: sql.prepare(text).all(...values) }),
    first: async () => sql.prepare(text).get(...values),
  });
  return { prepare: (text) => ({ ...bound(text, []), bind: (...values) => bound(text, values) }), rows: () => sql.prepare("SELECT contact, invite_code, told_at FROM waitlist ORDER BY contact").all().map((r) => ({ ...r })) };
}
const post = (body) => new Request("https://poopalz.com/api/waitlist", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body) });
const row = (contact, invite_code = null, told_at = null) => ({ contact, invite_code, told_at });

test("one spelling per person, or nothing", () => {
  assert.equal(readContact(" Pal@Example.com "), "pal@example.com");
  for (const number of ["(415) 555-0123", "415.555.0123", "1 415 555 0123", "+1 (415) 555‑0123", "0014155550123"]) assert.equal(readContact(number, "US"), "+14155550123", number);
  assert.equal(readContact("+44 7700 900123", "US"), "+447700900123");
  for (const wrong of ["", undefined, "nope", "a@b", "911", "555-0123", "+0123456789", "call 4155550123", "1".repeat(30)]) assert.equal(readContact(wrong, "US"), null, String(wrong));
  assert.equal(readContact("07700 900123", "GB"), null, "no country code, so nobody knows whose number it is");
});

test("signing up again changes nothing, and a later invite is kept if there was none", async () => {
  const DB = database();
  const send = async (body) => (await worker.fetch(post(body), { DB })).json();
  const first = await send({ contact: "+1 415 555 0123" });
  assert.match(first.message, /text you once/);
  assert.deepEqual(await send({ contact: "+14155550123", invite: "K7QP2XWM" }), first);
  await send({ contact: "+14155550123", invite: "other123" });
  assert.match((await send({ contact: "Pal@Example.com" })).message, /email you once/);
  assert.deepEqual(DB.rows(), [row("+14155550123", "k7qp2xwm"), row("pal@example.com")]);
  assert.equal((await worker.fetch(post({ contact: "nope" }), { DB })).status, 400);
});

test("nobody hears before the app is on Google Play; then each person hears once and is forgotten", async () => {
  const DB = database();
  const mail = [];
  const env = { DB, EMAIL_FROM: "support@poopalz.com", EMAIL: { send: async (m) => { mail.push(m); } } };
  for (const [contact, invite] of [["a@example.com", "k7qp2xwm"], ["b@example.com"], ["+14155550123"]]) await worker.fetch(post({ contact, invite }), env);
  await worker.scheduled({}, env);
  assert.equal(mail.length, 0);
  const live = { ...env, PLAY_PACKAGE: "com.poopalz.app" };
  await worker.scheduled({}, live);
  await worker.scheduled({}, live);
  assert.deepEqual(mail.map((m) => m.to).sort(), ["a@example.com", "b@example.com"]);
  assert.match(mail.find((m) => m.to === "a@example.com").text, /poopalz\.com\/p\/k7qp2xwm\n/);
  assert.match(mail.find((m) => m.to === "b@example.com").text, /poopalz\.com\/get\n/);
  assert.deepEqual(DB.rows(), [row("+14155550123")], "the phone waits until something can text it");
});

test("a message that fails is tried again; one cut off halfway is not", async () => {
  const DB = database();
  for (const contact of ["a@example.com", "b@example.com"]) await worker.fetch(post({ contact }), { DB });
  await DB.prepare("UPDATE waitlist SET told_at = 'then' WHERE contact = ?1").bind("b@example.com").run();
  await tellEveryone(DB, { email: async () => { throw new Error("down"); } });
  assert.deepEqual(DB.rows(), [row("a@example.com"), row("b@example.com", null, "then")]);
  const told = [];
  await tellEveryone(DB, { email: async (to) => { told.push(to); } });
  assert.deepEqual(told, ["a@example.com"]);
});
