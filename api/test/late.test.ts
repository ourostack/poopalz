import { createExecutionContext, runInDurableObject, waitOnExecutionContext } from "cloudflare:test";
import { afterEach, beforeAll, describe, expect, it, vi } from "vitest";
import worker, { type Env } from "../src/index";
import { resetJwtCache } from "../src/push";
import { withThing } from "../src/room";
import { account, call, env, freshIp, makeP8, palUp, soon, type TestAccount } from "./helpers";

// A pal who comes in after they've flushed gets in anyway, and what they leave waits.

const NEW = "loo=anyone&late=1";
const BACK = `${NEW}&return=1`;
const MINUTE = 60_000;

class Phone {
  heard: any[] = [];
  closed = false;
  constructor(public who: TestAccount, public drop: string, public socket: WebSocket) {
    socket.accept();
    socket.addEventListener("message", (event) => { this.heard.push(JSON.parse(String(event.data))); });
    socket.addEventListener("close", () => { this.closed = true; });
  }
  say(message: unknown) { this.socket.send(JSON.stringify(message)); }
  get hi() { return this.heard.find((m) => m.t === "hi"); }
  get here(): any[] { return [...this.heard].reverse().find((m) => m.people)?.people ?? []; }
  get others(): any[] { return this.here.filter((one) => one.seat !== this.hi.you); }
  get names(): string[] { return this.others.map((one) => one.name ?? "somebody").sort(); }
  private made = 0;
  chuck(over: object = {}) {
    const id = `${this.hi.you}`.padStart(4, "0") + `${this.made++}`.padStart(4, "0");
    this.say({ t: "put", chucked: true, thing: { id, kind: "goodOl", n: 1, by: 0, x: 0.5, y: 0.5, vx: 0, vy: -1, held: false, age: 0, f: this.hi.f, ...over } });
    return id;
  }
}

const looOf = async (who: TestAccount) => (await env.DB.prepare("SELECT loo FROM here WHERE account_id = ?1").bind(who.id).first<{ loo: string }>())?.loo;
const change = (loo: string, how: (it: any) => void | Promise<void>) => runInDurableObject(env.ROOMS.getByName(loo) as any, how as any);

async function knock(who: TestAccount, drop: string, query = NEW, e: Env = env): Promise<Response> {
  const exec = createExecutionContext();
  const headers = { upgrade: "websocket", "cf-connecting-ip": freshIp(), authorization: `Bearer ${who.token}` };
  const res = await worker.fetch(new Request(`https://api.poopalz.test/v1/drops/${drop}/play?${query}`, { headers }), e, exec);
  await waitOnExecutionContext(exec);
  return res;
}
async function enter(who: TestAccount, drop: string, query?: string, e?: Env): Promise<Phone> {
  const res = await knock(who, drop, query, e);
  expect(res.status).toBe(101);
  const phone = new Phone(who, drop, res.webSocket!);
  await soon(() => expect(phone.hi).toBeDefined());
  return phone;
}
async function send(who: TestAccount, body: object = {}, e?: Env): Promise<string> {
  const res = await call("/v1/drops", { token: who.token, body: { type: "goodOl", to: "all", loo: "anyone", ...body }, env: e });
  expect(res.status).toBe(201);
  return res.body.drop.id;
}
const leave = async (phone: Phone) => {
  phone.say({ t: "bye" });
  await soon(async () => expect(await looOf(phone.who)).toBeUndefined());
};
/** They went, and flushed. */
async function went(who: TestAccount, body: object = {}, query = NEW): Promise<string> {
  const drop = await send(who, body);
  await leave(await enter(who, drop, query));
  return drop;
}
const people = (...names: string[]) => Promise.all(names.map((name) => account(name)));
/** The first, and their pals, who are all each other's pals too. */
async function pals(...names: string[]) {
  const all = await people(...names);
  for (let a = 0; a < all.length; a++) for (let b = a + 1; b < all.length; b++) await palUp(all[a], all[b]);
  return all;
}
const waiting = async (who: TestAccount) => (await call("/v1/waiting", { token: who.token })).body.visits as any[];
const inWords = async (who: TestAccount) => (await waiting(who)).map((one) => `${one.from.name}: ${one.things.map((it: any) => it.emoji ?? it.kind).join(" ")}`);
const saw = (who: TestAccount, visits: any[]) =>
  call("/v1/waiting/seen", { token: who.token, body: { visits: visits.map((one) => ({ dropId: one.dropId, from: one.from.id, left: one.left })) } });
const ago = (drop: string, ms: number) => env.DB.prepare("UPDATE drops SET at = ?2 WHERE id = ?1").bind(drop, new Date(Date.now() - ms).toISOString()).run();
const rows = async (drop: string) => (await env.DB.prepare("SELECT COUNT(*) AS n FROM late WHERE drop_id = ?1").bind(drop).first<{ n: number }>())!.n;
const counted = async (name: string) => (await env.DB.prepare("SELECT SUM(count) AS n FROM event_counts WHERE name = ?1").bind(name).first<{ n: number | null }>())?.n ?? 0;

describe("a pal who comes in too late", () => {
  it("gets in, is told they've flushed, and what they chuck in waits with who and when", async () => {
    const [riley, jordan] = await pals("Riley", "Jordan");
    const drop = await went(riley, { type: "pizza" });
    const two = await enter(jordan, drop);
    expect(two.hi.late).toBe("Riley");
    expect(two.others).toEqual([]);
    const id = two.chuck({ emoji: "🌹" });
    two.chuck();
    await soon(async () => expect(await inWords(riley)).toEqual(["Jordan: 🌹 goodOl"]));
    await leave(two);
    const [visit] = await waiting(riley);
    expect(visit).toMatchObject({ dropId: drop, type: "pizza", from: { id: jordan.id, name: "Jordan" } });
    expect(visit.things[0]).toEqual({ id, kind: "goodOl", emoji: "🌹" });
    expect(Math.abs(Date.now() - Date.parse(visit.came))).toBeLessThan(MINUTE);
    expect(await waiting(jordan)).toEqual([]);
  });

  it("is only told it waits if whoever flushed has an app that shows it, and an older app of their own hears what it does today", async () => {
    const [riley, jordan] = await pals("Riley", "Jordan");
    const old = await went(riley, {}, "loo=anyone");
    expect((await knock(jordan, old)).status).toBe(409);
    const drop = await went(riley);
    expect((await knock(jordan, drop, "loo=anyone")).status).toBe(409);
    expect((await knock(jordan, drop, "late=1")).status).toBe(409);
    expect([await rows(old), await rows(drop)]).toEqual([0, 0]);
    expect((await knock(jordan, drop)).status).toBe(101);
    // They've gone back to a build that can't show them who came.
    await went(riley, {}, "loo=anyone");
    const sam = await account("Sam");
    await palUp(riley, sam);
    const last = await went(riley, {}, "loo=anyone");
    expect((await knock(sam, last)).status).toBe(409);
  });

  it("isn't too late while they're still going, however full it is", async () => {
    const [riley, jordan] = await pals("Riley", "Jordan");
    const one = await enter(riley, await send(riley), NEW);
    await change(one.hi.loo, (it) => {
      for (let i = 1; i < 30; i++) it.loo.people.push({ ...it.loo.people[0], id: `fake-${i}`, seat: 100 + i, pals: [], told: [], drop: null });
    });
    expect((await knock(jordan, one.drop)).status).toBe(409);
    expect(await rows(one.drop)).toBe(0);
  });

  it("goes straight in to a newer one they were told about, and isn't told of one they weren't", async () => {
    const [riley, jordan, sam] = await pals("Riley", "Jordan", "Sam");
    const old = await went(riley);
    const now = await enter(riley, await send(riley, { to: [jordan.id] }), NEW);
    const two = await enter(jordan, old);
    expect(two.hi).toMatchObject({ loo: now.hi.loo });
    expect(two.hi.late).toBeUndefined();
    const three = await enter(sam, old);
    expect(three.hi.loo).not.toBe(now.hi.loo);
    expect(three.hi.late).toBe("Riley");
    expect(three.others).toEqual([]);
    three.chuck();
    await soon(async () => expect(await inWords(riley)).toEqual(["Sam: goodOl"]));
  });

  it("has a day to get in, and never gets in on a 🚨", async () => {
    const [riley, jordan] = await pals("Riley", "Jordan");
    const drop = await went(riley);
    await ago(drop, 23 * 60 * MINUTE);
    await leave(await enter(jordan, drop));
    await ago(drop, 25 * 60 * MINUTE);
    expect((await knock(jordan, drop)).status).toBe(409);
    const alarm = await went(riley, { type: "warning" });
    expect((await knock(jordan, alarm)).status).toBe(409);
  });

  it("stays on their own poo if they're having one", async () => {
    const [riley, jordan] = await pals("Riley", "Jordan");
    const drop = await went(riley);
    const mine = await enter(jordan, await send(jordan), NEW);
    expect((await knock(jordan, drop)).status).toBe(409);
    expect(mine.closed).toBe(false);
    expect(await looOf(jordan)).toBe(mine.hi.loo);
  });

  it("isn't too late when that phone is only still on its way in", async () => {
    const [riley, jordan] = await pals("Riley", "Jordan");
    await went(riley);
    const drop = await send(riley);
    expect((await knock(jordan, drop)).status).toBe(409);
    expect(await rows(drop)).toBe(0);
  });

  it("shares it with other late pals only if those two could share one, and it all waits together", async () => {
    const [riley, jordan, sam, lee] = await pals("Riley", "Jordan", "Sam", "Lee");
    await call("/v1/blocks", { token: jordan.token, body: { id: lee.id } });
    const drop = await went(riley);
    const [a, b, c] = [await enter(jordan, drop), await enter(sam, drop), await enter(lee, drop)];
    expect(b.hi.loo).toBe(a.hi.loo);
    expect(c.hi.loo).not.toBe(a.hi.loo);
    expect([a.names, c.names]).toEqual([["Sam"], []]);
    a.chuck({ emoji: "🌹" });
    b.chuck({ emoji: "🍕" });
    c.chuck({ emoji: "🎈" });
    await soon(async () => expect(await inWords(riley)).toEqual(["Jordan: 🌹", "Sam: 🍕", "Lee: 🎈"]));
  });

  it("sees nothing of a block between them and somebody in there", async () => {
    const [riley, jordan, sam] = await pals("Riley", "Jordan", "Sam");
    await call("/v1/blocks", { token: sam.token, body: { id: jordan.id } });
    const drop = await send(riley);
    const one = await enter(riley, drop, NEW);
    await enter(sam, drop);
    const two = await enter(jordan, drop);
    expect(two.hi.late).toBe("Riley");
    expect(two.hi.loo).not.toBe(one.hi.loo);
    expect(two.others).toEqual([]);
  });

  it("leaves ten at most, with one of everything before more of the same", async () => {
    const [riley, jordan] = await pals("Riley", "Jordan");
    const two = await enter(jordan, await went(riley));
    for (let i = 0; i < 14; i++) two.chuck();
    two.chuck({ emoji: "🌹" });
    await soon(async () => expect((await waiting(riley))[0].things.at(-1).emoji).toBe("🌹"));
    expect((await waiting(riley))[0].things).toHaveLength(10);
    const all = Array.from({ length: 10 }, (_, i) => ({ id: `${i}`, kind: "goodOl", emoji: `${i}` }));
    expect(withThing(all, { id: "a", kind: "goodOl", emoji: "a" })).toBeNull();
  });

  it("counts as an answer, for the streak", async () => {
    const [riley, jordan] = await pals("Riley", "Jordan");
    const drop = await went(riley);
    await enter(jordan, drop);
    expect(await env.DB.prepare("SELECT account_id FROM answers WHERE drop_id = ?1").bind(drop).first("account_id")).toBe(jordan.id);
  });

  it("gets back to the same loo when their line drops, and it closes once they've gone", async () => {
    const [riley, jordan] = await pals("Riley", "Jordan");
    const drop = await went(riley);
    const two = await enter(jordan, drop);
    two.socket.close();
    const again = await enter(jordan, drop, `${NEW}&back=${two.hi.loo}`);
    expect(again.hi).toMatchObject({ loo: two.hi.loo, late: "Riley" });
    await leave(again);
    await change(two.hi.loo, (it) => expect(it.closed).toBe(true));
  });
});

describe("going back in", () => {
  it("puts them in with the pal, as nobody's poo", async () => {
    const [riley, jordan, sam] = await pals("Riley", "Jordan", "Sam");
    const drop = await went(riley);
    const before = await env.DB.prepare("SELECT poo_count FROM accounts WHERE id = ?1").bind(riley.id).first("poo_count");
    const two = await enter(jordan, drop);
    const one = await enter(riley, drop, BACK);
    expect(one.hi).toMatchObject({ loo: two.hi.loo, back: true });
    expect(one.hi.drop).toBeUndefined();
    expect(one.names).toEqual(["Jordan"]);
    await soon(() => expect(two.others).toMatchObject([{ name: "Riley", poo: false, host: true }]));
    expect(await env.DB.prepare("SELECT poo_count FROM accounts WHERE id = ?1").bind(riley.id).first("poo_count")).toBe(before);
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM drops WHERE from_id = ?1").bind(riley.id).first("n")).toBe(1);
    expect((await call("/v1/feed", { token: sam.token })).body.items.map((item: any) => item.here)).toEqual([false]);
    // It stays open for whoever is left, either way round.
    await leave(two);
    expect(one.closed).toBe(false);
    const three = await enter(sam, drop);
    expect(three.hi.loo).toBe(one.hi.loo);
    await leave(one);
    expect(three.closed).toBe(false);
    await soon(() => expect(three.others).toEqual([]));
  });

  it("keeps nothing they've watched land, and goes on keeping once they've left again", async () => {
    const [riley, jordan] = await pals("Riley", "Jordan");
    const drop = await went(riley);
    const two = await enter(jordan, drop);
    two.chuck({ emoji: "🌹" });
    await soon(async () => expect(await inWords(riley)).toEqual(["Jordan: 🌹"]));
    const one = await enter(riley, drop, BACK);
    expect(await inWords(riley)).toEqual(["Jordan: 🌹"]);
    await saw(riley, await waiting(riley));
    two.chuck({ emoji: "🍕" });
    await soon(() => expect(one.heard.some((m) => m.t === "put" && m.thing.emoji === "🍕")).toBe(true));
    expect(await waiting(riley)).toEqual([]);
    await leave(one);
    two.chuck({ emoji: "🎈" });
    await soon(async () => expect(await inWords(riley)).toEqual(["Jordan: 🎈"]));
  });

  it("still gets them in when the pal has left, with what was left, once", async () => {
    const [riley, jordan] = await pals("Riley", "Jordan");
    const drop = await went(riley);
    const two = await enter(jordan, drop);
    two.chuck({ emoji: "🌹" });
    await soon(async () => expect(await inWords(riley)).toEqual(["Jordan: 🌹"]));
    await leave(two);
    const one = await enter(riley, drop, BACK);
    expect(one.hi.back).toBe(true);
    expect(one.others).toEqual([]);
    expect(await inWords(riley)).toEqual(["Jordan: 🌹"]);
    expect((await saw(riley, await waiting(riley))).status).toBe(200);
    expect(await waiting(riley)).toEqual([]);
    expect(await env.DB.prepare("SELECT things FROM late WHERE drop_id = ?1").bind(drop).first("things")).toBe("[]");
  });

  it("still shows them what was left before the pal went out and came in again", async () => {
    const [riley, jordan] = await pals("Riley", "Jordan");
    const drop = await went(riley);
    const two = await enter(jordan, drop);
    two.chuck({ emoji: "🌹" });
    await soon(async () => expect(await inWords(riley)).toEqual(["Jordan: 🌹"]));
    await leave(two);
    const again = await enter(jordan, drop);
    const one = await enter(riley, drop, BACK);
    expect(one.hi.loo).toBe(again.hi.loo);
    expect(await inWords(riley)).toEqual(["Jordan: 🌹"]);
    expect((await waiting(riley))[0].here).toBe(true);
    await leave(again);
    await soon(async () => expect((await waiting(riley))[0].here).toBe(false));
  });

  it("doesn't say they're there once they're on a poo they left them out of", async () => {
    const [riley, jordan, lee] = await pals("Riley", "Jordan", "Lee");
    const drop = await went(riley);
    const two = await enter(jordan, drop);
    two.chuck({ emoji: "🌹" });
    await soon(async () => expect(await inWords(riley)).toEqual(["Jordan: 🌹"]));
    await enter(riley, drop, BACK);
    expect((await waiting(riley))[0].here).toBe(true);
    await send(jordan, { to: [lee.id], with: drop });
    await soon(() => expect(two.here.some((one) => one.poo)).toBe(true));
    expect((await waiting(riley))[0].here).toBe(false);
  });

  it("counts a visit that left nothing as seen once they're in there together", async () => {
    const [riley, jordan] = await pals("Riley", "Jordan");
    const drop = await went(riley);
    await enter(jordan, drop);
    await soon(async () => expect(await inWords(riley)).toEqual(["Jordan: "]));
    await enter(riley, drop, BACK);
    await soon(async () => expect(await waiting(riley)).toEqual([]));
  });

  it("keeps what lands while their phone has no signal", async () => {
    const [riley, jordan] = await pals("Riley", "Jordan");
    const drop = await went(riley);
    const one = await enter(riley, drop, BACK);
    await change(one.hi.loo, (it) => {
      for (const [socket, line] of it.lines()) socket.serializeAttachment({ ...line, since: line.since - 20_000 });
    });
    const two = await enter(jordan, drop);
    expect(two.hi.loo).toBe(one.hi.loo);
    two.chuck({ emoji: "🌹" });
    await soon(async () => expect(await inWords(riley)).toEqual(["Jordan: 🌹"]));
  });

  it("puts everybody who comes at the same moment in one loo", async () => {
    const [riley, jordan, sam] = await pals("Riley", "Jordan", "Sam");
    const drop = await went(riley);
    for (let again = 0; again < 2; again++) {
      const all = await Promise.all([enter(jordan, drop), enter(sam, drop), enter(riley, drop, BACK)]);
      expect(new Set(all.map((one) => one.hi.loo)).size).toBe(1);
      for (const one of all) await leave(one);
    }
  });

  it("walks in on no poo they weren't told about, nor hears any more from whoever is having it", async () => {
    const [riley, jordan, sam, lee] = await pals("Riley", "Jordan", "Sam", "Lee");
    const drop = await went(riley);
    const two = await enter(jordan, drop);
    two.chuck({ emoji: "🌹" });
    await soon(async () => expect(await inWords(riley)).toEqual(["Jordan: 🌹"]));
    await send(jordan, { to: [lee.id], with: drop });
    await soon(() => expect(two.here.some((one) => one.poo)).toBe(true));
    two.chuck({ emoji: "🍕" });
    const three = await enter(sam, drop);
    const one = await enter(riley, drop, BACK);
    expect(three.hi.loo).not.toBe(two.hi.loo);
    expect(one.hi.loo).toBe(three.hi.loo);
    expect(await inWords(riley)).toEqual(["Jordan: 🌹"]);
  });

  it("finds a loo again when theirs closed while their line was down", async () => {
    const [riley] = await pals("Riley", "Jordan");
    const drop = await went(riley);
    const one = await enter(riley, drop, BACK);
    await leave(one);
    expect((await enter(riley, drop, `${BACK}&back=${one.hi.loo}`)).hi.back).toBe(true);
  });

  it("leaves them where they are if they're on another poo by now", async () => {
    const [riley, jordan] = await pals("Riley", "Jordan");
    const drop = await went(riley);
    const now = await send(riley);
    const one = await enter(riley, now, NEW);
    const two = await enter(jordan, now);
    const again = await enter(riley, drop, BACK);
    expect(again.hi).toMatchObject({ loo: one.hi.loo, drop: now });
    expect(two.closed).toBe(false);
    expect(two.heard.some((m) => m.t === "flush")).toBe(false);
  });

  it("is their poo again if they never flushed", async () => {
    const [riley, jordan] = await pals("Riley", "Jordan");
    const drop = await send(riley);
    const one = await enter(riley, drop, NEW);
    await change(one.hi.loo, async (it) => { await it.remove(it.loo.people[0]); });
    const two = await enter(jordan, drop);
    expect(two.hi.late).toBe("Riley");
    const again = await enter(riley, drop, NEW);
    expect(again.hi).toMatchObject({ loo: two.hi.loo, drop });
    await soon(() => expect(two.others).toMatchObject([{ name: "Riley", poo: true, host: true }]));
  });

  it("only shows them what they've been shown as seen", async () => {
    const [riley, jordan, sam] = await pals("Riley", "Jordan", "Sam");
    const two = await enter(jordan, await went(riley));
    two.chuck({ emoji: "🌹" });
    await soon(async () => expect(await inWords(riley)).toEqual(["Jordan: 🌹"]));
    const shown = await waiting(riley);
    await new Promise((done) => setTimeout(done, 5));
    two.chuck({ emoji: "🍕" });
    await soon(async () => expect(await inWords(riley)).toEqual(["Jordan: 🌹 🍕"]));
    await saw(riley, shown);
    await saw(sam, await waiting(riley));
    expect(await inWords(riley)).toEqual(["Jordan: 🌹 🍕"]);
    // Saying which ones were shown leaves only the rest.
    const [{ dropId, from, left, things }] = shown;
    const say = (these: unknown, who = riley) => call("/v1/waiting/seen", { token: who.token, body: { visits: [{ dropId, from: from.id, left, things: these }] } });
    expect((await say(things, sam)).status).toBe(200);
    expect(await inWords(riley)).toEqual(["Jordan: 🌹 🍕"]);
    // Another thing with the same ID isn't the one that was shown.
    expect((await say([{ ...things[0], emoji: "🦄" }])).status).toBe(200);
    expect(await inWords(riley)).toEqual(["Jordan: 🌹 🍕"]);
    expect((await say(things)).status).toBe(200);
    expect(await inWords(riley)).toEqual(["Jordan: 🍕"]);
    await saw(riley, await waiting(riley));
    expect(await waiting(riley)).toEqual([]);
    for (const bad of [{}, { dropId, from: from.id, left, things: "all" }, { dropId, from: from.id, left, things: [null] }, { dropId, from: from.id, left, things: ["0a1b2c3d"] }]) {
      expect((await call("/v1/waiting/seen", { token: riley.token, body: { visits: [bad] } })).status).toBe(400);
    }
  });
});

describe("what waits is gone", () => {
  /** Jordan is in Riley's loo late, and has left a 🌹. */
  async function left() {
    const [riley, jordan] = await pals("Riley", "Jordan");
    const drop = await went(riley);
    const two = await enter(jordan, drop);
    two.chuck({ emoji: "🌹" });
    await soon(async () => expect(await inWords(riley)).toEqual(["Jordan: 🌹"]));
    return { riley, jordan, drop, two };
  }

  it.each<[string, (it: Awaited<ReturnType<typeof left>>) => Promise<unknown>]>([
    ["a block", ({ riley, jordan }) => call("/v1/blocks", { token: riley.token, body: { id: jordan.id } })],
    ["a block the other way", ({ riley, jordan }) => call("/v1/blocks", { token: jordan.token, body: { id: riley.id } })],
    ["no longer being pals", ({ riley, jordan }) => call(`/v1/pals/${jordan.id}`, { method: "DELETE", token: riley.token })],
    ["deleting the poo", ({ riley, drop }) => call(`/v1/drops/${drop}`, { method: "DELETE", token: riley.token })],
    ["deleting their account", ({ riley }) => call("/v1/me", { method: "DELETE", token: riley.token })],
    ["the pal deleting theirs", ({ jordan }) => call("/v1/me", { method: "DELETE", token: jordan.token })],
  ])("after %s, and so is whoever was still in there", async (_, how) => {
    const it = await left();
    await how(it);
    await soon(() => expect(it.two.closed).toBe(true));
    expect(await rows(it.drop)).toBe(0);
    expect((await knock(it.jordan, it.drop)).status).toBeGreaterThanOrEqual(400);
    expect(await rows(it.drop)).toBe(0);
  });

  it("after a week, and a day after it was seen, with its pictures kept until then", async () => {
    const { riley, drop } = await left();
    const id = crypto.randomUUID();
    const old = new Date(Date.now() - 2 * 86_400_000).toISOString();
    await env.DB.prepare("INSERT INTO pictures (id, drop_id, from_id, png, at) VALUES (?1, ?2, ?3, x'00', ?4)").bind(id, drop, riley.id, old).run();
    await env.DB.prepare("UPDATE late SET came_at = ?1, things = json_array(json_object('id', '0', 'kind', 'goodOl', 'picture', ?2)) WHERE drop_id = ?3").bind(old, id, drop).run();
    const clean = () => worker.scheduled({} as any, env);
    const pictures = () => env.DB.prepare("SELECT COUNT(*) AS n FROM pictures WHERE id = ?1").bind(id).first("n");
    await clean();
    expect([await rows(drop), await pictures()]).toEqual([1, 1]);
    await saw(riley, await waiting(riley));
    await clean();
    expect([await rows(drop), await pictures()]).toEqual([0, 0]);
    await env.DB.prepare("INSERT INTO late (drop_id, account_id, came_at, left_at) SELECT id, from_id, ?1, ?1 FROM drops WHERE id = ?2").bind(new Date(Date.now() - 8 * 86_400_000).toISOString(), drop).run();
    expect(await waiting(riley)).toEqual([]);
    await clean();
    expect(await rows(drop)).toBe(0);
  });
});

describe("the ping", () => {
  let pushEnv: Env;
  beforeAll(async () => { pushEnv = { ...env, APNS_KEY_P8: (await makeP8()).pem, APNS_KEY_ID: "HR6Z29AZ4T", APNS_TEAM_ID: "743GT2AJ24" }; });
  afterEach(() => { vi.restoreAllMocks(); resetJwtCache(); });

  /** Everything this phone hears from here on. */
  async function listen(who: TestAccount) {
    const heard: any[] = [];
    const token = "ab".repeat(32);
    await call("/v1/devices", { token: who.token, body: { apnsToken: token, environment: "sandbox" } });
    vi.spyOn(globalThis, "fetch").mockImplementation(async (url, init) => {
      if (String(url).endsWith(token)) heard.push({ ...JSON.parse(String(init?.body)), replaces: new Headers(init?.headers).get("apns-collapse-id"), until: Number(new Headers(init?.headers).get("apns-expiration")) * 1000 });
      return new Response(null, { status: 200 });
    });
    return heard;
  }

  it("says who came, once for each pal and poo, in one notification that grows", async () => {
    const [riley, jordan, sam] = await pals("Riley", "Jordan", "Sam");
    const drop = await went(riley);
    const heard = await listen(riley);
    const two = await enter(jordan, drop, NEW, pushEnv);
    await leave(two);
    await enter(jordan, drop, NEW, pushEnv);
    await enter(sam, drop, NEW, pushEnv);
    expect(heard).toHaveLength(2);
    expect(heard[0]).toMatchObject({ kind: "late", dropId: drop });
    expect(heard[0].aps.alert.title).toMatch(/Jordan.*your loo/);
    expect(heard[0].aps.alert.body).toContain("Tap to see if they're still in there");
    expect(Math.abs(heard[0].until - Date.now() - 60 * MINUTE)).toBeLessThan(MINUTE);
    expect(heard[1].aps.alert.title).toContain("Sam and Jordan");
    expect(heard[1].replaces).toBe(heard[0].replaces);
    expect(await counted("pushed_late")).toBeGreaterThanOrEqual(2);
  });

  it("isn't sent for a pal they muted, an hour on, when they're back in there, or when they're on another poo", async () => {
    const [riley, jordan, sam, lee, cal] = await pals("Riley", "Jordan", "Sam", "Lee", "Cal");
    await call(`/v1/pals/${jordan.id}`, { method: "PATCH", token: riley.token, body: { muted: true } });
    const drop = await went(riley);
    const heard = await listen(riley);
    await enter(jordan, drop, NEW, pushEnv);
    const one = await enter(riley, drop, BACK, pushEnv);
    await enter(sam, drop, NEW, pushEnv);
    await leave(one);
    const now = await enter(riley, await send(riley, { to: [jordan.id] }, pushEnv), NEW, pushEnv);
    const three = await enter(lee, drop, NEW, pushEnv);
    three.chuck();
    await soon(async () => expect((await inWords(riley)).at(-1)).toBe("Lee: goodOl"));
    await leave(now);
    await ago(drop, 61 * MINUTE);
    await enter(cal, drop, NEW, pushEnv);
    expect(heard).toEqual([]);
  });

  it("isn't sent about a pal who is in there with them already, or has been", async () => {
    const [riley, jordan, sam] = await pals("Riley", "Jordan", "Sam");
    const sams = await went(sam);
    const drop = await went(riley);
    const two = await enter(jordan, drop);
    const three = await enter(sam, drop);
    expect(three.hi.loo).toBe(two.hi.loo);
    const toSam = await listen(sam);
    const again = await enter(jordan, sams, NEW, pushEnv);
    expect(again.hi).toMatchObject({ loo: two.hi.loo, late: "Riley" });
    expect(toSam).toEqual([]);
    expect(await rows(sams)).toBe(0);

    const next = await went(riley);
    const one = await enter(riley, next, BACK);
    const four = await enter(jordan, next);
    expect(four.hi.loo).toBe(one.hi.loo);
    await soon(async () => expect(await env.DB.prepare("SELECT seen FROM late WHERE drop_id = ?1").bind(next).first("seen")).toBe(1));
    await leave(one);
    const toRiley = await listen(riley);
    await enter(jordan, next, `${NEW}&back=${four.hi.loo}`, pushEnv);
    expect(toRiley).toEqual([]);
  });

  it("names nobody they've blocked, and nor does what waits", async () => {
    const [riley, jordan, sam] = await pals("Riley", "Jordan", "Sam");
    const drop = await went(riley);
    const heard = await listen(riley);
    await leave(await enter(jordan, drop, NEW, pushEnv));
    // A block of somebody whose name they couldn't see leaves the two of them pals.
    await env.DB.prepare("INSERT INTO blocks (account_id, blocked_id, created_at) VALUES (?1, ?2, ?3)").bind(riley.id, jordan.id, new Date().toISOString()).run();
    await enter(sam, drop, NEW, pushEnv);
    expect(heard).toHaveLength(2);
    expect(heard[1].aps.alert.title).toContain("Sam");
    expect(heard[1].aps.alert.title).not.toContain("Jordan");
    expect(await inWords(riley)).toEqual(["Sam: "]);
  });
});
