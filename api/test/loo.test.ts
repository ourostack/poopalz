import { createExecutionContext, runDurableObjectAlarm, runInDurableObject, waitOnExecutionContext } from "cloudflare:test";
import { afterEach, beforeAll, describe, expect, it, vi } from "vitest";
import worker, { type Env } from "../src/index";
import { resetJwtCache } from "../src/push";
import { account, call, env, freshIp, makeP8, palUp, type TestAccount, soon } from "./helpers";

// One loo for everybody going at the same time: who ends up where, what each of them sees, and how it ends.

class Phone {
  heard: any[] = [];
  closed = false;
  constructor(public who: TestAccount, public drop: string, public socket: WebSocket) {
    socket.accept();
    socket.addEventListener("message", (event) => { this.heard.push(JSON.parse(String(event.data))); });
    socket.addEventListener("close", () => { this.closed = true; });
  }
  say(message: unknown) { this.socket.send(JSON.stringify(message)); }
  got(t: string) { return this.heard.filter((m) => m.t === t); }
  async wait(t: string, count = 1) {
    await soon(() => expect(this.got(t).length).toBeGreaterThanOrEqual(count));
    return this.got(t)[count - 1];
  }
  get hi() { return this.got("hi")[0]; }
  /** Everybody here, as this phone has it now. */
  get here(): any[] { return [...this.heard].reverse().find((m) => m.people)?.people ?? []; }
  /** Everybody else, in a few words: "Riley 🍕", "Riley's pal", "somebody". */
  get others(): string[] {
    return this.here.filter((one) => one.seat !== this.hi.you)
      .map((one) => (one.name ?? (one.pal ? `${one.pal}'s pal` : "somebody")) + (one.kind ? ` ${one.kind}` : one.poo ? " pooping" : "") + (one.asleep ? " asleep" : ""));
  }
}

const thing = (over: object = {}) => ({ id: "0a1b2c3d", kind: "goodOl", n: 1, by: 0, x: 0.5, y: 0.5, vx: 0, vy: -1, held: false, age: 0, f: 0, ...over });

async function knock(who: TestAccount, dropId: string, query = "loo=anyone", e: Env = env, more: Record<string, string> = {}): Promise<Response> {
  const exec = createExecutionContext();
  const headers = { upgrade: "websocket", "cf-connecting-ip": freshIp(), authorization: `Bearer ${who.token}`, ...more };
  const res = await worker.fetch(new Request(`https://api.poopalz.test/v1/drops/${dropId}/play?${query}`, { headers }), e, exec);
  await waitOnExecutionContext(exec);
  return res;
}
async function enter(who: TestAccount, dropId: string, query?: string, e?: Env, more?: Record<string, string>): Promise<Phone> {
  const res = await knock(who, dropId, query, e, more);
  expect(res.status).toBe(101);
  const phone = new Phone(who, dropId, res.webSocket!);
  await phone.wait("hi");
  return phone;
}
const send = async (who: TestAccount, body: object = {}, e?: Env): Promise<string> => {
  const res = await call("/v1/drops", { token: who.token, body: { type: "goodOl", to: "all", loo: "anyone", ...body }, env: e });
  expect(res.status).toBe(201);
  return res.body.drop.id;
};
/** Sends one and sits down. */
const poop = async (who: TestAccount, body: object = {}) => enter(who, await send(who, body));
const room = (loo: string) => env.ROOMS.getByName(loo);
const looOf = async (who: TestAccount) => (await env.DB.prepare("SELECT loo FROM here WHERE account_id = ?1").bind(who.id).first<{ loo: string }>())?.loo;
/** Reaches into a room, for what would take 30 phones or ten minutes. */
const change = (loo: string, how: (it: any) => void | Promise<void>) => runInDurableObject(room(loo) as any, how as any);
const people = (...names: string[]) => Promise.all(names.map((name) => account(name)));
/** Pals in a line: each knows the next. */
async function chain(...names: string[]) {
  const all = await people(...names);
  for (let i = 1; i < all.length; i++) await palUp(all[i - 1], all[i]);
  return all;
}

describe("who ends up where", () => {
  it("says in the feed who is still in there", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const here = async (who: TestAccount) => (await call("/v1/feed", { token: who.token })).body.items.map((item: any) => item.here);
    const one = await poop(riley);
    expect(await here(jordan)).toEqual([true]);
    one.say({ t: "bye" });
    await soon(async () => expect(await here(jordan)).toEqual([false]));
  });

  it("never lets the feed hint at a block", async () => {
    const [sam, riley, jordan] = await chain("Sam", "Riley", "Jordan");
    const drop = await send(riley);
    await enter(riley, drop);
    await enter(sam, drop);
    const here = async () => (await call("/v1/feed", { token: jordan.token })).body.items[0].here;
    expect(await here()).toBe(true);
    await env.DB.prepare("INSERT INTO blocks (account_id, blocked_id, created_at) VALUES (?1, ?2, ?3)").bind(sam.id, jordan.id, new Date().toISOString()).run();
    expect(await here()).toBe(false);
    expect((await knock(jordan, drop)).status).toBe(409);
  });

  it("puts pals who go at the same time in one loo", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const one = await poop(riley, { type: "pizza" });
    expect(one.others).toEqual([]);
    const two = await poop(jordan, { type: "spicy" });
    expect(two.others).toEqual(["Riley pizza"]);
    await soon(() => expect(one.others).toEqual(["Jordan spicy"]));
  });

  it("shows a 🧱 only to phones that can read one, and a 💩 to the rest", async () => {
    const [host, a, b] = await people("Host", "A", "B");
    for (const pal of [a, b]) await palUp(host, pal);
    const knows = { "x-poopalz-kinds": "any" };
    const drop = await send(host, { type: "brick" });
    const one = await enter(host, drop, undefined, undefined, knows);
    const [newer, older] = [await enter(a, drop, undefined, undefined, knows), await enter(b, drop)];
    expect(newer.others).toContain("Host brick");
    expect(older.others).toContain("Host goodOl");
    one.say({ t: "put", chucked: true, thing: thing({ kind: "splash" }) });
    expect((await newer.wait("put")).thing.kind).toBe("splash");
    expect((await older.wait("put")).thing.kind).toBe("goodOl");
    one.say({ t: "all", things: [thing({ id: "0a1b2c3e", kind: "brick" }), thing({ id: "0a1b2c3f", kind: "pizza" })] });
    expect((await newer.wait("all")).things.map((it: any) => it.kind)).toEqual(["brick", "pizza"]);
    expect((await older.wait("all")).things.map((it: any) => it.kind)).toEqual(["goodOl", "pizza"]);
  });

  it("does it when they send at the very same moment", async () => {
    for (let i = 0; i < 5; i++) {
      const pair = await chain("Riley", "Jordan");
      const drops = await Promise.all(pair.map((who) => send(who)));
      const phones = await Promise.all(pair.map((who, n) => enter(who, drops[n])));
      await soon(() => expect(phones.map((phone) => phone.others)).toEqual([["Jordan goodOl"], ["Riley goodOl"]]));
    }
  });

  it("does it at the very same moment when one of them was slow to get here", async () => {
    for (let i = 0; i < 5; i++) {
      const pair = await chain("Riley", "Jordan");
      const drops = await Promise.all(pair.map((who, n) => send(who, n ? { at: new Date(Date.now() - 30_000).toISOString() } : {})));
      const phones = await Promise.all(pair.map((who, n) => enter(who, drops[n])));
      await soon(() => expect(phones.map((phone) => phone.others)).toEqual([["Jordan goodOl"], ["Riley goodOl"]]));
    }
  });

  it("says nobody is there until their phone is", async () => {
    const [riley, jordan, sam] = await chain("Riley", "Jordan", "Sam");
    const one = await poop(riley);
    const id = await send(jordan);
    expect(one.others).toEqual([]);
    expect((await knock(sam, id)).status).toBe(409);
    await enter(jordan, id);
    await soon(() => expect(one.others).toHaveLength(1));
  });

  it("picks the loo with most people pooping", async () => {
    const [ari, one, two, three] = await people("Ari", "One", "Two", "Three");
    for (const pal of [one, two, three]) await palUp(ari, pal);
    await palUp(two, three);
    await poop(one);
    await poop(two);
    await poop(three);
    expect([...(await poop(ari)).others].sort()).toEqual(["Three goodOl", "Two goodOl"]);
  });

  it("picks the oldest of two just as full", async () => {
    const [ari, one, two] = await people("Ari", "One", "Two");
    for (const pal of [one, two]) await palUp(ari, pal);
    await poop(two);
    const first = await send(one);
    await env.DB.prepare("UPDATE drops SET at = ?1 WHERE id = ?2").bind(new Date(Date.now() - 60_000).toISOString(), first).run();
    await enter(one, first);
    expect((await poop(ari)).others).toEqual(["One goodOl"]);
  });

  it("gives you your own when a pal didn't tell you, you didn't tell them, or yours waited in the outbox", async () => {
    const [riley, jordan, sam] = await people("Riley", "Jordan", "Sam");
    await palUp(riley, jordan);
    await palUp(riley, sam);
    await poop(riley, { to: [sam.id] });
    expect((await poop(jordan)).others).toEqual([]);
    expect((await poop(sam, { to: [riley.id] })).others).toEqual(["Riley goodOl"]);
    const [a, b] = await chain("A", "B");
    await poop(a);
    await send(b, { at: new Date().toISOString(), loo: undefined });
    expect(await looOf(b)).toBeUndefined();
  });

  it("still seats a first try that was slow to start, at the time it happened", async () => {
    const [a, b] = await chain("A", "B");
    const there = await poop(a);
    const at = new Date(Date.now() - 180_000).toISOString();
    const slow = await poop(b, { at });
    expect(slow.hi.loo).toBe(there.hi.loo);
    const { items } = (await call("/v1/feed", { token: a.token })).body;
    expect(items.find((item: { id: string }) => item.id === slow.drop).at).toBe(at);
  });

  it("lets a pal in on any drop there, to the same loo", async () => {
    const [riley, jordan, sam] = await chain("Riley", "Jordan", "Sam");
    const one = await poop(riley, { type: "pizza" });
    const two = await poop(jordan, { type: "spicy" });
    const visitor = await enter(sam, two.drop);
    // Sam only knows Jordan.
    expect(visitor.others).toEqual(["Jordan's pal pooping", "Jordan spicy"]);
    await soon(() => expect(one.others).toEqual(["Jordan spicy", "Jordan's pal"]));
    expect(JSON.stringify(visitor.heard)).not.toMatch(/Riley|pizza/);
    expect(JSON.stringify(one.heard)).not.toContain("Sam");
  });

  it("never says a pal is there with a poo they didn't tell you about", async () => {
    const [riley, jordan, sam] = await people("Riley", "Jordan", "Sam");
    for (const [a, b] of [[riley, jordan], [riley, sam], [jordan, sam]]) await palUp(a, b);
    await poop(riley);
    await poop(jordan, { to: [riley.id] });
    const third = await poop(sam);
    expect(third.others).toEqual(["Riley goodOl", "Riley's pal pooping"]);
    expect(JSON.stringify(third.heard)).not.toContain("Jordan");
  });

  it("holds 30, and the next one gets their own", async () => {
    const [host, last] = await people("Host", "Last");
    await palUp(host, last);
    const first = await poop(host);
    await change((await looOf(host))!, (it) => {
      for (let i = 1; i < 30; i++) it.loo.people.push({ ...it.loo.people[0], id: `fake-${i}`, seat: i, pals: [], told: [], drop: null });
    });
    expect((await poop(last)).others).toEqual([]);
    expect((await knock(last, first.drop)).status).toBe(409);
  });

  it("gives everybody a colour, a different one until they run out", async () => {
    const all = await people("Host", "A", "B", "C");
    for (const pal of all.slice(1)) await palUp(all[0], pal);
    const host = await poop(all[0]);
    for (const pal of all.slice(1)) await enter(pal, host.drop);
    await soon(() => expect(host.here.map((one) => one.hue)).toEqual([0, 1, 2, 3]));
  });
});

describe("people who shouldn't meet", () => {
  it("keeps somebody blocked out of a shared loo", async () => {
    const [riley, jordan, sam] = await people("Riley", "Jordan", "Sam");
    for (const [a, b] of [[riley, jordan], [riley, sam], [jordan, sam]]) await palUp(a, b);
    await call("/v1/blocks", { token: jordan.token, body: { id: sam.id } });
    const one = await poop(riley);
    await poop(jordan);
    expect((await poop(sam)).others).toEqual([]);
    expect((await knock(sam, one.drop)).status).toBe(409);
    await soon(() => expect(one.others).toEqual(["Jordan goodOl"]));
  });

  it("parts them when it happens in there, and lets the one who goes start again", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const one = await poop(riley);
    const two = await poop(jordan);
    await call("/v1/blocks", { token: riley.token, body: { id: jordan.id } });
    await soon(() => expect(two.closed).toBe(true));
    // Their own poo isn't over: the phone comes back to a loo of its own.
    expect(two.got("over")).toEqual([]);
    expect((await enter(jordan, two.drop)).others).toEqual([]);
    await soon(() => expect(one.others).toEqual([]));
  });

  it("parts them in a third person's loo", async () => {
    const [host, a, b] = await people("Host", "A", "B");
    for (const [x, y] of [[host, a], [host, b], [a, b]]) await palUp(x, y);
    const one = await poop(host);
    await enter(a, one.drop);
    const out = await enter(b, one.drop);
    await call(`/v1/pals/${b.id}`, { method: "DELETE", token: a.token });
    await out.wait("over");
    await soon(() => expect(one.others).toEqual(["A"]));
  });

  it("keeps two apart who parted while one was on the way in", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const one = await poop(riley);
    const loo = one.hi.loo;
    await room(loo).part(riley.id, jordan.id);
    expect(await room(loo).sit({ id: jordan.id, name: "Jordan", drop: null, kind: null, visiting: one.drop, v: 2, strangers: true, anyKind: false }, loo)).toBeNull();
  });

  it("looks again when somebody comes in while it's checking", async () => {
    const [host, a, b] = await people("Host", "A", "B");
    for (const pal of [a, b]) await palUp(host, pal);
    await palUp(a, b);
    const one = await poop(host);
    await env.DB.prepare("INSERT INTO blocks (account_id, blocked_id, created_at) VALUES (?1, ?2, ?3)").bind(a.id, b.id, new Date().toISOString()).run();
    const guest = (who: TestAccount) => ({ id: who.id, name: who.name, drop: null, kind: null, visiting: one.drop, v: 2 as const, strangers: true });
    let seated: unknown[] = [];
    await change(one.hi.loo, async (it) => { seated = await Promise.all([a, b].map((who) => it.sit(guest(who), one.hi.loo))); });
    expect(seated.filter(Boolean)).toHaveLength(1);
  });

  it("keeps strangers apart until both have been told they could meet", async () => {
    for (const query of ["", "loo=pals"]) {
      const [riley, jordan, sam] = await chain("Riley", "Jordan", "Sam");
      const middle = await poop(jordan);
      await poop(riley);
      expect((await knock(sam, middle.drop, query)).status).toBe(409);
      expect((await knock(sam, middle.drop)).status).toBe(101);
    }
  });
});

describe("somebody you'd rather not sit with", () => {
  it("can be blocked and reported by their seat, known or not", async () => {
    const [riley, jordan, sam] = await chain("Riley", "Jordan", "Sam");
    const [one, two] = [await poop(riley), await poop(jordan)];
    const three = await enter(sam, two.drop);
    await soon(() => expect(one.others).toHaveLength(2));
    const { seat } = one.here.find((face) => face.pal === "Jordan");
    // They were pals once. An email with what Sam wrote then would say who the stranger is.
    await env.DB.batch([
      env.DB.prepare("INSERT INTO drops (id, from_id, type, at, words) VALUES ('before', ?1, 'pizza', '2026-01-01T00:00:00.000Z', 'Mum says hi')").bind(sam.id),
      env.DB.prepare("INSERT INTO drop_recipients (drop_id, to_id) VALUES ('before', ?1)").bind(riley.id),
    ]);
    const sent: any[] = [];
    const e = { ...env, EMAIL: { send: async (mail: any) => { sent.push(mail); } }, EMAIL_FROM: "hello@poopalz.com" } as any;
    expect((await call("/v1/blocks", { env: e, token: riley.token, body: { loo: one.hi.loo, seat, report: true } })).status).toBe(201);
    expect(sent).toHaveLength(1);
    expect(sent[0].text).not.toContain("Mum");
    await three.wait("over");
    await soon(() => expect(one.others).toEqual(["Jordan goodOl"]));
    const row = await env.DB.prepare("SELECT reported_at FROM blocks WHERE account_id = ?1 AND blocked_id = ?2").bind(riley.id, sam.id).first<{ reported_at: string }>();
    expect(row?.reported_at).toBeTruthy();
    // An empty seat, your own, no loo at all, or the seat of somebody in the loo you were in before is nobody.
    const { loo } = one.hi;
    for (const [who, at, where] of [[riley, seat, loo], [riley, 0, loo], [sam, 0, loo], [riley, 1, "another"], [riley, 1, undefined]] as const) {
      expect((await call("/v1/blocks", { token: who.token, body: { loo: where, seat: at } })).status).toBe(400);
    }
    expect(one.others).toEqual(["Jordan goodOl"]);
  });

  it("isn't given away when it's a pal who left you out", async () => {
    const [riley, jordan, sam] = await people("Riley", "Jordan", "Sam");
    for (const [a, b] of [[riley, jordan], [riley, sam], [jordan, sam]]) await palUp(a, b);
    await poop(riley);
    const two = await poop(jordan, { to: [riley.id] });
    const three = await poop(sam);
    const { seat } = three.here.find((face) => face.pal === "Riley");
    expect((await call("/v1/blocks", { token: sam.token, body: { loo: three.hi.loo, seat } })).status).toBe(201);
    const pals = await call("/v1/pals", { token: sam.token });
    expect(pals.body.pals.map((pal: any) => pal.name).sort()).toEqual(["Jordan", "Riley"]);
    // But they never share one again.
    await soon(() => expect([two.closed, three.closed]).toContain(true));
    const next = await enter(sam, await send(sam));
    expect(next.others.join()).not.toContain("Riley's pal");
  });
});

describe("the play", () => {
  it("asks one phone to hand over what's there, and carries it", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const one = await poop(riley);
    const two = await enter(jordan, one.drop);
    expect(await one.wait("hand")).toEqual({ t: "hand", to: 1 });
    one.say({ t: "all", to: 1, things: [thing()] });
    expect((await two.wait("all")).things).toEqual([thing()]);
    two.say({ t: "put", thing: thing({ n: 2 }) });
    expect((await one.wait("put")).thing).toEqual(thing({ n: 2, by: 1 }));
  });

  it("flushes it on every phone, and nothing thrown before that comes back", async () => {
    const [riley, jordan, sam] = await chain("Riley", "Jordan", "Sam");
    const [a, b] = [await poop(riley), await poop(jordan)];
    const c = await enter(sam, b.drop);
    a.say({ t: "bye" });
    expect(await b.wait("flush")).toEqual({ t: "flush", by: 0, f: 1 });
    await c.wait("flush");
    c.say({ t: "put", thing: thing() });
    c.say({ t: "all", things: [thing()] });
    c.say({ t: "put", thing: thing({ id: "11111111", f: 1 }) });
    expect((await b.wait("put")).thing.id).toBe("11111111");
    expect(b.got("put")).toHaveLength(1);
    expect(b.got("all")).toEqual([]);
    expect((await enter(sam, b.drop)).hi.f).toBe(1);
  });
});

describe("a poo somebody drew", () => {
  it("is their face to the pals who were told, and nobody else", async () => {
    const [ari, jordan, sam] = await people("Ari", "Jordan", "Sam");
    await palUp(ari, jordan);
    await palUp(jordan, sam);
    const [a, b, c] = [await poop(ari), await poop(jordan), await poop(sam)];
    const png = new Uint8Array(60);
    png.set([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52, 0, 0, 0, 9, 0, 0, 0, 9]);
    const { id } = (await call(`/v1/drops/${a.hi.drop}/pictures?drawn=1`, { token: ari.token, rawBody: png })).body;
    await soon(() => expect(b.here.find((one) => one.seat === a.hi.you)).toMatchObject({ name: "Ari", picture: id }));
    expect(c.here.find((one) => one.seat === a.hi.you)).toBeTruthy();
    expect(JSON.stringify(c.here)).not.toContain(id);
    // Still, once they've been gone so long that they come back to a new place.
    await room((await looOf(ari))!).out(ari.id);
    const back = await enter(ari, a.drop);
    expect([back.hi.loo, back.hi.you]).not.toEqual([a.hi.loo, a.hi.you]);
    expect(back.here.find((one) => one.seat === back.hi.you)).toMatchObject({ picture: id });
  });
});

describe("something's brewing", () => {
  it("lands as the same drop, in the same loo, and only then is it a poo", async () => {
    const [ari, jordan, sam, kim] = await people("Ari", "Jordan", "Sam", "Kim");
    for (const pal of [jordan, sam, kim]) await palUp(ari, pal);
    const e = { ...env, APNS_KEY_P8: (await makeP8()).pem, APNS_KEY_ID: "HR6Z29AZ4T", APNS_TEAM_ID: "743GT2AJ24" };
    const a = await poop(ari, { type: "warning", to: [jordan.id, sam.id], words: "Pray for me" });
    expect(a.here[0]).toMatchObject({ poo: false, kind: "warning" });
    const b = await enter(jordan, a.drop);
    expect(b.others).toEqual(["Ari warning"]);
    await call(`/v1/drops/${a.drop}/reactions`, { token: sam.token, body: { emoji: "🫡" } });
    for (const [i, who] of [jordan, sam, kim].entries()) await call("/v1/devices", { token: who.token, body: { apnsToken: `ab${i}`.padStart(64, "0"), environment: "sandbox" } });
    const pushed: string[] = [];
    vi.spyOn(globalThis, "fetch").mockImplementation(async (input) => { pushed.push(String(input instanceof Request ? input.url : input)); return new Response(null, { status: 200 }); });

    const landing = { type: "pizza", to: [], brewed: a.drop, clientId: "landing-1", loo: "anyone" };
    const done = await call("/v1/drops", { token: ari.token, env: e, body: landing });
    expect(done.body.drop).toMatchObject({ id: a.drop, type: "pizza", recipientCount: 2, words: "Pray for me" });
    await soon(() => expect(b.here.find((one) => one.name === "Ari")).toMatchObject({ poo: true, kind: "pizza" }));
    // Sam answered and isn't here. Jordan saw it land, and Kim was never told.
    expect(pushed).toEqual([expect.stringContaining("ab1")]);
    // Again, and from another phone of theirs, changes nothing.
    expect((await call("/v1/drops", { token: ari.token, body: landing })).status).toBe(200);
    expect((await call("/v1/drops", { token: ari.token, body: { ...landing, type: "spicy", clientId: "landing-2" } })).body).toMatchObject({ duplicate: true, drop: { type: "pizza" } });
    const { results } = await env.DB.prepare("SELECT type, (SELECT poo_count FROM accounts WHERE id = ?1) AS poos FROM drops WHERE from_id = ?1").bind(ari.id).all();
    expect(results).toEqual([{ type: "pizza", poos: 1 }]);
    a.say({ t: "bye" });
    expect(await b.wait("over")).toBeTruthy();
  });

  /** Pushes that reach Apple, as "who: what they read". Everybody named has a phone. */
  async function phones(...who: TestAccount[]) {
    const e = { ...env, APNS_KEY_P8: (await makeP8()).pem, APNS_KEY_ID: "HR6Z29AZ4T", APNS_TEAM_ID: "743GT2AJ24" };
    for (const [i, one] of who.entries()) await call("/v1/devices", { token: one.token, body: { apnsToken: `cd${i}`.padStart(64, "0"), environment: "sandbox" } });
    const pushed: string[] = [];
    vi.spyOn(globalThis, "fetch").mockImplementation(async (input, init) => {
      const url = String(input instanceof Request ? input.url : input);
      const said = JSON.parse(String(init?.body ?? "{}")).aps?.alert;
      pushed.push(`${who[Number(/cd(\d)$/.exec(url)![1])].name}: ${said?.body}`);
      return new Response(null, { status: 200 });
    });
    const landing = async (from: TestAccount, body: object) => (await call("/v1/drops", { token: from.token, env: e, body })).body;
    return { pushed, landing };
  }
  const read = async (who: TestAccount) => (await call("/v1/feed", { token: who.token })).body.items.map((one: any) => `${one.type} ${one.words ?? ""}`.trim());

  it("is another poo when somebody who heard the 🚨 is left out of it", async () => {
    const [ari, jordan, sam] = await people("Ari", "Jordan", "Sam");
    for (const pal of [jordan, sam]) await palUp(ari, pal);
    const { pushed, landing } = await phones(jordan, sam);
    for (const more of [{ clientId: "warning-1" }, {}]) {
      const { drop } = await landing(ari, { type: "warning", to: "all", clientId: "warning-1" });
      await call(`/v1/drops/${drop.id}/reactions`, { token: jordan.token, body: { emoji: "🫡" } });
      pushed.length = 0;
      // The second time round, under the 🚨's own key, as if its answer was lost.
      const body = { type: "pizza", to: [sam.id], words: "Only for Sam", brewed: drop.id, clientId: "landing-1", ...more };
      const { drop: landed } = await landing(ari, body);
      expect(landed.id).not.toBe(drop.id);
      expect(await landing(ari, body)).toMatchObject({ duplicate: true, drop: { id: landed.id } });
      expect(pushed).toEqual(["Sam: Only for Sam"]);
      expect(await read(jordan)).toEqual(["warning"]);
      await env.DB.prepare("DELETE FROM drops WHERE from_id = ?1").bind(ari.id).run();
    }
  });

  it("tells whoever is picked as well, and never the words from before", async () => {
    const [ari, jordan, sam] = await people("Ari", "Jordan", "Sam");
    for (const pal of [jordan, sam]) await palUp(ari, pal);
    const { pushed, landing } = await phones(jordan, sam);
    const { drop } = await landing(ari, { type: "warning", to: [sam.id], words: "Not a word to Jordan" });
    pushed.length = 0;
    expect((await landing(ari, { type: "pizza", to: "all", brewed: drop.id })).drop).toMatchObject({ id: drop.id, recipientCount: 2 });
    expect(pushed.map((one) => one.split(":")[0]).sort()).toEqual(["Jordan", "Sam"]);
    expect(pushed.join()).not.toContain("Not a word");
    expect([await read(jordan), await read(sam)]).toEqual([["pizza"], ["pizza"]]);
  });

  it("says a line for what it turned out to be, in the push and in the feed", async () => {
    const [ari, jordan] = await people("Ari", "Jordan");
    await palUp(ari, jordan);
    const { pushed, landing } = await phones(jordan);
    const { drop } = await landing(ari, { type: "warning", to: "all", line: 2 });
    expect(drop.ourLine).toBe("🚨 Ari is running. You know why. 🏃");
    await call(`/v1/drops/${drop.id}/reactions`, { token: jordan.token, body: { emoji: "🫡" } });
    pushed.length = 0;
    const { drop: landed } = await landing(ari, { type: "pizza", to: [], line: 3, brewed: drop.id });
    expect(landed).toMatchObject({ id: drop.id, ourLine: "📦 Ari has returned the pizza. 🍕" });
    expect(pushed).toEqual([`Jordan: ${landed.ourLine}`]);
    expect((await call("/v1/feed", { token: jordan.token })).body.items[0].ourLine).toBe(landed.ourLine);
  });

  it("keeps their own words, in the push and in the feed, and has no line behind them", async () => {
    const [ari, jordan] = await people("Ari", "Jordan");
    await palUp(ari, jordan);
    const { pushed, landing } = await phones(jordan);
    const { drop } = await landing(ari, { type: "warning", to: "all", words: "Pray for me" });
    await call(`/v1/drops/${drop.id}/reactions`, { token: jordan.token, body: { emoji: "🫡" } });
    pushed.length = 0;
    await landing(ari, { type: "pizza", to: [], line: 3, brewed: drop.id });
    expect(pushed).toEqual(["Jordan: Pray for me"]);
    expect(await read(jordan)).toEqual(["pizza Pray for me"]);
    // Taken down after a report.
    await env.DB.prepare("UPDATE drops SET words = NULL WHERE from_id = ?1").bind(ari.id).run();
    const [item] = (await call("/v1/feed", { token: jordan.token })).body.items;
    expect([item.type, item.words, item.ourLine]).toEqual(["pizza", undefined, undefined]);
  });

  it("takes new words, and says so when they can't go", async () => {
    const [ari] = await chain("Ari", "Jordan");
    const { landing } = await phones();
    for (const [words, left] of [["It was a big one", "It was a big one"], ["x".repeat(101), undefined]]) {
      const { drop } = await landing(ari, { type: "warning", to: "all", words: "Pray for me" });
      expect((await landing(ari, { type: "pizza", to: "all", brewed: drop.id, words })).drop.words).toBe(left);
    }
  });

  it("pushes nobody twice when the first answer got lost, and only pals", async () => {
    const [ari, jordan, sam] = await people("Ari", "Jordan", "Sam");
    for (const pal of [jordan, sam]) await palUp(ari, pal);
    const { pushed, landing } = await phones(jordan, sam);
    const warning = { type: "warning", to: "all", clientId: "warning-1" };
    const { drop } = await landing(ari, warning);
    await call(`/v1/drops/${drop.id}/reactions`, { token: jordan.token, body: { emoji: "🫡" } });
    pushed.length = 0;
    await landing(ari, { ...warning, type: "pizza" });
    expect(pushed.map((one) => one.split(":")[0])).toEqual(["Jordan"]);
    // The 🚨 tries once more, from a phone that never heard.
    expect(await landing(ari, warning)).toMatchObject({ duplicate: true, drop: { id: drop.id, type: "pizza" } });

    const next = (await landing(ari, { type: "warning", to: "all" })).drop;
    await call(`/v1/drops/${next.id}/reactions`, { token: jordan.token, body: { emoji: "🫡" } });
    await call(`/v1/pals/${jordan.id}`, { method: "DELETE", token: ari.token });
    pushed.length = 0;
    await landing(ari, { type: "pizza", to: [], brewed: next.id });
    expect(pushed).toEqual([]);
  });

  it("finds the 🚨 by either key once it has landed, and lands when the two cross", async () => {
    const [ari, jordan] = await chain("Ari", "Jordan");
    const warning = { type: "warning", to: "all", clientId: "warning-1" };
    const { landing } = await phones(jordan);
    const { drop } = await landing(ari, warning);
    await landing(ari, { type: "pizza", to: [], brewed: drop.id, clientId: "landing-1" });
    for (const clientId of ["warning-1", "landing-1"]) expect(await landing(ari, { ...warning, clientId })).toMatchObject({ duplicate: true, drop: { id: drop.id, type: "pizza" } });
    for (let n = 0; n < 5; n++) {
      const both = { to: "all", clientId: `crossing-${n}` };
      await Promise.all([landing(ari, { ...both, type: "warning" }), landing(ari, { ...both, type: "pizza" })]);
    }
    expect(await read(jordan)).toEqual(Array(6).fill("pizza"));
  });

  it("lands once when the app and iOS both send it at the same moment", async () => {
    const [ari, jordan] = await chain("Ari", "Jordan");
    const { landing } = await phones(jordan);
    for (let n = 0; n < 5; n++) {
      const { drop } = await landing(ari, { type: "warning", to: "all", clientId: `warning-${n}` });
      const twice = { type: "pizza", to: "all", brewed: drop.id, clientId: `landing-${n}` };
      for (const got of await Promise.all([landing(ari, twice), landing(ari, twice)])) expect(got.drop.id).toBe(drop.id);
    }
    expect(await read(jordan)).toEqual(Array(5).fill("pizza"));
  });

  it("is too late after a day, or for a throne in a loo they're only visiting", async () => {
    const [ari, jordan] = await chain("Ari", "Jordan");
    // With no `loo`, so Ari has no place anywhere.
    const post = async (body: object) => (await call("/v1/drops", { token: ari.token, body: { to: "all", ...body } })).body.drop.id;
    const old = await post({ type: "warning" });
    await env.DB.prepare("UPDATE drops SET at = ?2 WHERE id = ?1").bind(old, new Date(Date.now() - 25 * 3_600_000).toISOString()).run();
    expect(await post({ type: "pizza", brewed: old })).not.toBe(old);
    const drop = await post({ type: "warning" });
    const b = await poop(jordan);
    await enter(ari, b.drop);
    await soon(() => expect(b.others).toEqual(["Ari"]));
    expect(await post({ type: "pizza", to: [], brewed: drop, at: new Date(Date.now() - 1000).toISOString() })).toBe(drop);
    expect(b.others).toEqual(["Ari"]);
  });

  it("goes out with nothing flushed if it was a false alarm", async () => {
    const [ari, jordan] = await chain("Ari", "Jordan");
    const [a, b] = [await poop(ari, { type: "warning" }), await poop(jordan)];
    expect(b.others).toEqual(["Ari warning"]);
    a.say({ t: "bye" });
    await soon(() => expect(b.others).toEqual([]));
    expect(b.got("flush")).toEqual([]);
    // It lands later: it joins the pal who has been going meanwhile.
    await send(ari, { brewed: a.drop });
    expect((await enter(ari, a.drop)).hi.loo).toBe(b.hi.loo);
  });

  it("knows a 🚨 whose answer never reached the phone, and only ever takes your own", async () => {
    const [ari, jordan] = await chain("Ari", "Jordan");
    const drop = await send(ari, { type: "warning", clientId: "warning-1" });
    expect((await call("/v1/drops", { token: ari.token, body: { type: "pizza", to: "all", clientId: "warning-1" } })).body.drop).toMatchObject({ id: drop, type: "pizza" });
    const theirs = await send(jordan, { type: "warning" });
    expect(await send(ari, { type: "spicy", brewed: theirs })).not.toBe(theirs);
    expect(await env.DB.prepare("SELECT type FROM drops WHERE id = ?1").bind(theirs).first("type")).toBe("warning");
  });
});

describe("the 🚽", () => {
  it("adds up what everybody says they got in, once, and flushes itself every 25", async () => {
    const [ari, jordan] = await chain("Ari", "Jordan");
    const [a, b] = [await poop(ari), await poop(jordan)];
    a.say({ t: "in", mine: 20 });
    expect((await b.wait("in")).score).toBe(20);
    for (const mine of [20, 3, -1, 1.5, "9", null]) a.say({ t: "in", mine });
    b.say({ t: "in", mine: 6 });
    expect((await a.wait("in", 2)).score).toBe(26);
    expect(await b.wait("flush")).toEqual({ t: "flush", by: 1, f: 1, full: 25 });
    // Their share stays when they go, and coming back doesn't add it again.
    b.say({ t: "bye" });
    await a.wait("flush", 2);
    const again = await enter(ari, a.hi.drop);
    expect(again.hi).toMatchObject({ score: 26, mine: 20 });
    again.say({ t: "in", mine: 21 });
    expect((await again.wait("in")).score).toBe(27);
  });

  it("doesn't add yours again when you come back after losing your place", async () => {
    const [ari, jordan] = await chain("Ari", "Jordan");
    const a = await poop(ari);
    const b = await enter(jordan, a.drop);
    b.say({ t: "in", mine: 5 });
    await a.wait("in");
    b.socket.close();
    await soon(() => expect(a.others).toEqual(["Jordan asleep"]));
    await change(a.hi.loo, async (it) => { it.loo.people[1].left = 0; await it.ctx.storage.setAlarm(Date.now() + 60_000); });
    await runDurableObjectAlarm(room(a.hi.loo) as any);
    await soon(() => expect(a.others).toEqual([]));
    expect((await enter(jordan, a.drop)).hi).toMatchObject({ you: 2, score: 5, mine: 5 });
  });

  it("keeps the score while it sleeps, and counts loos that scored and filled", async () => {
    const count = async (name: string) => (await env.DB.prepare("SELECT SUM(count) AS n FROM event_counts WHERE name = ?1").bind(name).first<{ n: number | null }>())?.n ?? 0;
    const before = await count("loo_filled");
    const [ari] = await chain("Ari", "Jordan");
    const a = await poop(ari);
    a.say({ t: "in", mine: 1000 });
    expect((await a.wait("in")).score).toBe(100);
    await change(a.hi.loo, async (it) => { expect(await it.ctx.storage.get("loo")).toMatchObject({ score: 100, scores: { [ari.id]: 1000 } }); });
    a.say({ t: "bye" });
    await soon(async () => expect(await count("loo_filled")).toBe(before + 1));
  });

  it("can't be kept flushing by one phone", async () => {
    const [ari, jordan] = await chain("Ari", "Jordan");
    const [a, b] = [await poop(ari), await poop(jordan)];
    for (const mine of [100, 200, 300, 400]) b.say({ t: "in", mine });
    expect((await a.wait("in", 4)).score).toBe(400);
    expect(a.got("flush")).toHaveLength(1);
    for (let n = 0; n < 5; n++) b.say({ t: "splat", to: 0 });
    b.say({ t: "in", mine: 401 });
    await a.wait("in", 5);
    expect(a.got("splat")).toHaveLength(1);
  });

  it("tells the other phones which ones a finger let go of", async () => {
    const [ari, jordan] = await chain("Ari", "Jordan");
    const [a, b] = [await poop(ari), await poop(jordan)];
    a.say({ t: "put", thing: thing({ thrown: true }) });
    expect((await b.wait("put")).thing.thrown).toBe(true);
  });

  it("tells everybody who got whom in the face, if they're there", async () => {
    const [ari, jordan] = await chain("Ari", "Jordan");
    const [a, b] = [await poop(ari), await poop(jordan)];
    a.say({ t: "splat", to: 9 });
    a.say({ t: "splat", to: 0 });
    a.say({ t: "splat", to: 1 });
    expect(await b.wait("splat")).toEqual({ t: "splat", by: 0, to: 1 });
    expect(b.heard.filter((one: any) => one.t === "splat")).toHaveLength(1);
  });
});

describe("an answer, for the streaks", () => {
  it("is coming in to look, and going too once there", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const answers = async () => (await env.DB.prepare("SELECT drop_id, account_id FROM answers WHERE account_id IN (?1, ?2)").bind(riley.id, jordan.id).all()).results;
    const one = await poop(riley);
    expect(await answers()).toEqual([]);
    await enter(jordan, one.drop);
    expect(await answers()).toEqual([{ drop_id: one.drop, account_id: jordan.id }]);
    const mine = await send(jordan, { with: one.drop });
    expect(await answers()).toContainEqual({ drop_id: mine, account_id: riley.id });
  });
});

describe("me too", () => {
  it("carries an emoji or a picture's name on a thing, and nothing else in their place", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const one = await poop(riley);
    const two = await enter(jordan, one.drop);
    two.say({ t: "put", thing: thing({ emoji: "🦄" }) });
    two.say({ t: "put", thing: thing({ id: "0a1b2c3e", emoji: "hello" }) });
    expect((await one.wait("put")).thing).toEqual(thing({ by: 1, emoji: "🦄" }));
    expect((await one.wait("put", 2)).thing).toEqual(thing({ id: "0a1b2c3e", by: 1 }));
    const picture = crypto.randomUUID();
    two.say({ t: "put", thing: thing({ id: "0a1b2c3f", picture }) });
    two.say({ t: "put", thing: thing({ id: "0a1b2c40", picture: "https://example.com" }) });
    expect((await one.wait("put", 3)).thing).toEqual(thing({ id: "0a1b2c3f", by: 1, picture }));
    expect((await one.wait("put", 4)).thing).toEqual(thing({ id: "0a1b2c40", by: 1 }));
  });

  it("only says what it was to the pals it went to", async () => {
    const [riley, jordan, sam] = await people("Riley", "Jordan", "Sam");
    for (const [a, b] of [[riley, jordan], [riley, sam], [jordan, sam]]) await palUp(a, b);
    const one = await poop(riley);
    const two = await enter(jordan, one.drop);
    const three = await enter(sam, one.drop);
    await send(two.who, { type: "spicy", to: [riley.id], with: one.drop });
    await soon(() => expect(one.others).toContain("Jordan spicy"));
    await soon(() => expect(three.others).toEqual(["Riley goodOl", "Riley's pal pooping"]));
    expect(JSON.stringify(three.heard)).not.toContain("spicy");
  });

  it("doesn't take an older app's pile once it has been flushed", async () => {
    const [riley, jordan, sam] = await people("Riley", "Jordan", "Sam");
    for (const [a, b] of [[riley, jordan], [riley, sam], [jordan, sam]]) await palUp(a, b);
    const one = await poop(riley);
    const two = await poop(jordan);
    const old = await enter(sam, one.drop, "");
    two.say({ t: "bye" });
    await one.wait("flush");
    old.say({ t: "all", things: [thing({ id: "22222222", f: undefined })] });
    old.say({ t: "put", thing: thing({ id: "33333333", f: undefined }) });
    expect((await one.wait("put")).thing.id).toBe("33333333");
    expect(one.got("all")).toEqual([]);
  });
});

describe("falling asleep and leaving", () => {
  it("goes on when the first one flushes, and ends when nobody pooping is left", async () => {
    const [riley, jordan, sam] = await chain("Riley", "Jordan", "Sam");
    const [one, two] = [await poop(riley), await poop(jordan)];
    const three = await enter(sam, two.drop);
    one.say({ t: "bye" });
    await soon(() => expect(two.others).toEqual(["Sam"]));
    expect(two.got("over")).toEqual([]);
    const loo = (await looOf(jordan))!;
    two.say({ t: "bye" });
    await three.wait("over");
    await soon(async () => expect((await env.DB.prepare("SELECT COUNT(*) AS n FROM here WHERE loo = ?1").bind(loo).first<{ n: number }>())!.n).toBe(0));
    expect(await runInDurableObject(room(loo), async (_room, state) => (await state.storage.list()).size)).toBe(0);
  });

  it("keeps a pocketed phone's place, and lets pals in meanwhile", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const one = await poop(riley);
    one.socket.close();
    let pal!: Phone;
    await soon(async () => {
      pal = await enter(jordan, one.drop);
      expect(pal.others).toEqual(["Riley goodOl asleep"]);
    });
    await runDurableObjectAlarm(room((await looOf(riley))!));
    expect(pal.got("over")).toEqual([]);
    const back = await enter(riley, one.drop);
    expect(back.hi.you).toBe(0);
    await soon(() => expect(pal.others).toEqual(["Riley goodOl"]));
  });

  it("closes once they've been asleep long enough", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const one = await poop(riley);
    const pal = await enter(jordan, one.drop);
    const loo = (await looOf(riley))!;
    one.socket.close();
    await soon(() => expect(pal.others).toEqual(["Riley goodOl asleep"]));
    const ended = async () => (await env.DB.prepare("SELECT name, SUM(count) AS n FROM event_counts WHERE name IN ('flushed', 'nodded_off') GROUP BY name ORDER BY name").all<{ name: string; n: number }>()).results.reduce((all, { name, n }) => ({ ...all, [name]: n }), { flushed: 0, nodded_off: 0 });
    const before = await ended();
    await change(loo, (it) => { it.loo.people[0].left -= 600_000; });
    await runDurableObjectAlarm(room(loo));
    await pal.wait("over");
    // Counted as a phone that never came back, not as a flush.
    await soon(async () => expect(await ended()).toEqual({ flushed: before.flushed, nodded_off: before.nodded_off + 1 }));
    // A phone that wakes up later still than that gets a loo of its own.
    expect((await enter(riley, one.drop)).others).toEqual([]);
  });

  it("lets a visitor back in after the pal they came for has gone", async () => {
    const [riley, jordan, sam] = await chain("Riley", "Jordan", "Sam");
    await poop(riley);
    const two = await poop(jordan);
    const three = await enter(sam, two.drop);
    const loo = (await looOf(sam))!;
    expect(three.hi.loo).toBe(loo);
    three.socket.close();
    two.say({ t: "bye" });
    await soon(async () => expect(await looOf(jordan)).toBeUndefined());
    expect((await knock(sam, two.drop)).status).toBe(409);
    expect((await enter(sam, two.drop, `loo=anyone&back=${loo}`)).others).toEqual(["somebody pooping"]);
  });

  it("is still pooping after tapping the push of a pal in the same loo", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const [one, two] = [await poop(riley, { type: "pizza" }), await poop(jordan)];
    const again = await enter(riley, two.drop);
    expect(again.hi).toMatchObject({ you: one.hi.you, loo: one.hi.loo, f: 0 });
    expect(again.here.find((face) => face.seat === one.hi.you)).toMatchObject({ poo: true, kind: "pizza" });
    two.say({ t: "bye" });
    await again.wait("flush");
    again.socket.close();
    expect((await enter(riley, two.drop, `loo=anyone&back=${one.hi.loo}`)).hi).toMatchObject({ you: one.hi.you, f: 1 });
  });

  it("is in one loo at a time", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const one = await poop(riley, { to: [jordan.id] });
    const [kim] = await people("Kim");
    await palUp(kim, jordan);
    const elsewhere = await poop(kim, { to: [jordan.id] });
    const first = await enter(jordan, one.drop);
    await enter(jordan, elsewhere.drop);
    await first.wait("moved");
    await soon(() => expect(one.others).toEqual([]));
  });

  it("forgets somebody who deletes their account", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const [one, two] = [await poop(riley), await poop(jordan)];
    expect((await call("/v1/me", { method: "DELETE", token: riley.token })).status).toBe(200);
    await soon(() => expect(two.others).toEqual([]));
    expect(one.closed).toBe(true);
    expect(await looOf(riley)).toBeUndefined();
  });

  it("ends an older app's visit when the first one leaves, though others are still going", async () => {
    const [riley, jordan, sam] = await people("Riley", "Jordan", "Sam");
    for (const pal of [jordan, sam]) await palUp(riley, pal);
    const one = await poop(riley);
    const two = await poop(jordan);
    const res = await knock(sam, one.drop, "");
    expect(res.status).toBe(409); // Jordan is a stranger, and an old app can't say so.
    await palUp(jordan, sam);
    const old = await enter(sam, one.drop, "");
    one.say({ t: "bye" });
    await old.wait("over");
    await soon(() => expect(two.others).toEqual([]));
    expect(two.got("over")).toEqual([]);
  });

  it("lets an older app join only the first one there", async () => {
    const [riley, jordan, sam] = await people("Riley", "Jordan", "Sam");
    for (const [a, b] of [[riley, jordan], [riley, sam], [jordan, sam]]) await palUp(a, b);
    await poop(riley);
    const two = await poop(jordan);
    expect((await knock(sam, two.drop, "")).status).toBe(409);
  });

  it("flushes for a phone whose line is down, but only the loo that poo is in", async () => {
    const [riley, jordan, kim] = await people("Riley", "Jordan", "Kim");
    await palUp(riley, jordan);
    await palUp(jordan, kim);
    const [one, two] = [await poop(riley), await poop(jordan)];
    const gone = (drop: string) => call(`/v1/drops/${drop}/play`, { method: "DELETE", token: jordan.token });
    // Not somebody else's.
    await gone(one.drop);
    expect(two.closed).toBe(false);
    two.socket.close();
    await soon(() => expect(one.others).toEqual(["Jordan goodOl asleep"]));
    expect((await gone(two.drop)).status).toBe(200);
    expect(await one.wait("flush")).toMatchObject({ by: 1 });
    // Said late, from another loo by now, it changes nothing.
    const three = await poop(kim, { to: [jordan.id] });
    const visiting = await enter(jordan, three.drop);
    await gone(two.drop);
    await gone(three.drop);
    expect(await looOf(jordan)).toBe(visiting.hi.loo);
    expect(three.got("flush")).toEqual([]);
  });

  it("tells a phone when another of theirs takes the place, and which poo is theirs", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const [one, two] = [await poop(riley), await poop(jordan)];
    const other = await enter(jordan, one.drop);
    expect(other.hi).toMatchObject({ you: two.hi.you, drop: two.drop });
    await two.wait("moved");
    expect(two.got("over")).toEqual([]);
    expect(one.others).toEqual(["Jordan goodOl"]);
  });

  it("stays put when the loo of the push they tapped won't have them", async () => {
    const [riley, jordan, kim, zed] = await people("Riley", "Jordan", "Kim", "Zed");
    for (const [a, b] of [[riley, jordan], [kim, zed], [riley, kim], [riley, zed]]) await palUp(a, b);
    await call("/v1/blocks", { token: riley.token, body: { id: zed.id } });
    const [one, two] = [await poop(jordan), await poop(riley, { to: [jordan.id] })];
    const three = await poop(kim);
    await poop(zed);
    expect((await knock(riley, three.drop)).status).toBe(409);
    expect(await looOf(riley)).toBe(two.hi.loo);
    expect(two.closed).toBe(false);
    expect(one.others).toEqual(["Riley goodOl"]);
    expect(one.got("flush")).toEqual([]);
  });

  it("is done on every phone of theirs when one of them flushes", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const [one, two] = [await poop(riley), await poop(jordan)];
    await call(`/v1/drops/${two.drop}/play`, { method: "DELETE", token: jordan.token });
    await two.wait("done");
    await one.wait("flush");
  });

  it("finds its way back when the answer to its me too got lost", async () => {
    const [riley, jordan, sam] = await people("Riley", "Jordan", "Sam");
    for (const [a, b] of [[riley, jordan], [riley, sam], [jordan, sam]]) await palUp(a, b);
    const one = await poop(riley);
    await poop(sam);
    const two = await enter(jordan, one.drop);
    const mine = await send(jordan, { with: one.drop });
    await soon(() => expect(two.got("who").at(-1).drop).toBe(mine));
    expect(one.got("who").at(-1).drop).toBe(one.drop);
    two.socket.close();
    one.say({ t: "bye" });
    await soon(async () => expect(await looOf(riley)).toBeUndefined());
    expect((await enter(jordan, one.drop, `loo=anyone&back=${two.hi.loo}`)).hi.drop).toBe(mine);
  });

  it("isn't kept open by somebody whose phone never came", async () => {
    const [riley, jordan, sam] = await people("Riley", "Jordan", "Sam");
    for (const [a, b] of [[riley, jordan], [riley, sam], [jordan, sam]]) await palUp(a, b);
    const one = await poop(riley);
    const two = await enter(sam, one.drop);
    await send(jordan);
    one.say({ t: "bye" });
    await two.wait("flush");
    expect(two.closed).toBe(false);
    await change(two.hi.loo, (it) => { it.loo.people.find((who: any) => !who.arrived).left -= 30_000; });
    await runDurableObjectAlarm(room(two.hi.loo));
    await two.wait("over");
  });

  it("gives a me too its own loo when everybody has just flushed", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const one = await poop(riley);
    const two = await enter(jordan, one.drop);
    one.say({ t: "bye" });
    await two.wait("over");
    const mine = await send(jordan, { with: one.drop });
    expect(await looOf(jordan)).toBeDefined();
    const again = await enter(jordan, mine);
    expect(again.here).toMatchObject([{ poo: true, name: "Jordan" }]);
    expect(again.hi.loo).not.toBe(two.hi.loo);
  });

  it("has no loo for a poo from days ago", async () => {
    const [riley] = await chain("Riley", "Jordan");
    const drop = await send(riley);
    await call(`/v1/drops/${drop}/play`, { method: "DELETE", token: riley.token });
    await env.DB.prepare("UPDATE drops SET at = ?1 WHERE id = ?2").bind(new Date(Date.now() - 2 * 86_400_000).toISOString(), drop).run();
    expect((await knock(riley, drop)).status).toBe(409);
  });

  it("notices a phone that has gone silent, and only keeps a visitor's place for a moment", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const one = await poop(riley);
    await enter(jordan, one.drop);
    const loo = (await looOf(riley))!;
    await runInDurableObject(room(loo), (_it, state) => {
      for (const socket of state.getWebSockets()) {
        const line = socket.deserializeAttachment();
        if (line?.seat === 1) socket.serializeAttachment({ ...line, since: line.since - 60_000 });
      }
    });
    await runDurableObjectAlarm(room(loo));
    await soon(() => expect(one.others).toEqual(["Jordan asleep"]));
    await change(loo, (it) => { expect(it.loo.people[1].left).not.toBeNull(); it.loo.people[1].left -= 30_000; });
    await runDurableObjectAlarm(room(loo));
    await soon(() => expect(one.others).toEqual([]));
  });

  it("leaves nothing running once it has closed, and never opens again", async () => {
    const [riley] = await chain("Riley", "Jordan");
    const one = await poop(riley);
    const loo = (await looOf(riley))!;
    one.say({ t: "bye" });
    await soon(async () => expect(await looOf(riley)).toBeUndefined());
    expect(await runInDurableObject(room(loo), (_it, state) => state.storage.getAlarm())).toBeNull();
    expect(await room(loo).sit({ id: riley.id, name: "Riley", drop: one.drop, kind: "goodOl", v: 2, strangers: true, anyKind: false }, loo)).toBeNull();
  });

  it("answers a retried send without opening another", async () => {
    const [riley] = await chain("Riley", "Jordan");
    const body = { type: "goodOl", to: "all", loo: "anyone", clientId: "one-poo-1234" };
    const first = await call("/v1/drops", { token: riley.token, body });
    const loo = await looOf(riley);
    const again = await call("/v1/drops", { token: riley.token, body });
    expect(again.body.drop.id).toBe(first.body.drop.id);
    expect(await looOf(riley)).toBe(loo);
  });
});

describe("who gets a push", () => {
  let pushEnv: Env;
  beforeAll(async () => { pushEnv = { ...env, APNS_KEY_P8: (await makeP8()).pem, APNS_KEY_ID: "HR6Z29AZ4T", APNS_TEAM_ID: "743GT2AJ24" }; });
  afterEach(() => { vi.restoreAllMocks(); resetJwtCache(); });

  /** Everybody's pushes from here on, as `[title, body]`. */
  async function listen(...who: TestAccount[]) {
    const tokens = new Map<string, any[]>();
    for (const [n, one] of who.entries()) {
      const token = (n + 10).toString(16).padStart(2, "0").repeat(32);
      tokens.set(token, []);
      await call("/v1/devices", { token: one.token, body: { apnsToken: token, environment: "sandbox" } });
    }
    vi.spyOn(globalThis, "fetch").mockImplementation(async (url, init) => {
      tokens.get(String(url).split("/").pop()!)?.push({ ...JSON.parse(String(init?.body)), replaces: new Headers(init?.headers).get("apns-collapse-id") });
      return new Response(null, { status: 200 });
    });
    return [...tokens.values()];
  }
  const said = (pushes: any[]) => pushes.map((push) => push.aps.alert.body);
  const visit = async (who: TestAccount, drop: string) => enter(who, drop, "loo=anyone", pushEnv);
  const leave = async (phone: Phone) => {
    phone.say({ t: "bye" });
    await soon(async () => expect(await looOf(phone.who)).toBeUndefined());
  };
  const away = async (phone: Phone) => {
    phone.socket.close();
    const loo = (await looOf(phone.who))!;
    await soon(() => change(loo, (it) => expect(it.loo.people.find((one: any) => one.id === phone.who.id).left).not.toBeNull()));
  };

  it("tells somebody whose phone is away who came to keep them company, once each, and only who they can see there", async () => {
    const [riley, jordan, sam, lee] = await people("Riley", "Jordan", "Sam", "Lee");
    for (const pal of [jordan, sam, lee]) await palUp(riley, pal);
    await call(`/v1/pals/${lee.id}`, { method: "PATCH", token: riley.token, body: { muted: true } });
    const [pushes] = await listen(riley);
    const one = await poop(riley);
    const two = await visit(jordan, one.drop);
    expect(pushes).toEqual([]); // Riley saw that.
    await leave(two);
    await away(one);
    const three = await visit(jordan, one.drop);
    await visit(lee, one.drop);
    await visit(sam, one.drop);
    expect(said(pushes)).toEqual(["🚪 Jordan came to keep you company.", "👋 Sam and Jordan barged in on you! Come and say hi."]);
    expect(new Set(pushes.map((push) => push.replaces)).size).toBe(1);
    expect(pushes[0].kind).toBe("company");
    await leave(three);
    await visit(jordan, one.drop);
    expect(pushes).toHaveLength(2);
  });

  it("doesn't tell them again when somebody who was there all along loses their line for a moment", async () => {
    const [riley, jordan, sam] = await people("Riley", "Jordan", "Sam");
    await palUp(riley, jordan);
    await palUp(riley, sam);
    const [pushes] = await listen(riley);
    const one = await poop(riley);
    const two = await visit(jordan, one.drop);
    await away(one);
    await visit(sam, one.drop);
    await away(two);
    await visit(jordan, one.drop);
    expect(said(pushes)).toEqual(["🚪 Sam came to keep you company."]);
  });

  it("names nobody who left them out, though they're both in there", async () => {
    const [riley, jordan, sam, lee] = await people("Riley", "Jordan", "Sam", "Lee");
    for (const [a, b] of [[riley, jordan], [riley, sam], [jordan, sam], [riley, lee]]) await palUp(a, b);
    const [pushes] = await listen(riley);
    const one = await poop(riley);
    const two = await poop(jordan);
    expect(two.hi.loo).toBe(one.hi.loo);
    await away(one);
    // Sam comes in on Jordan's, then goes too, and tells only Jordan.
    await visit(sam, two.drop);
    expect(said(pushes)).toEqual(["🚪 Sam came to keep you company."]);
    await send(sam, { with: two.drop, to: [jordan.id] }, pushEnv);
    await visit(lee, one.drop);
    expect(said(pushes).slice(1)).toEqual(["👋 Lee barged in on you! Come and say hi."]);
  });

  it("says so too when a pal sends one without knowing, and lands in the loo of a phone that's away", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const [pushes] = await listen(riley);
    await away(await poop(riley));
    await send(jordan, { line: 0 }, pushEnv);
    expect(pushes.map((push) => push.aps.alert.title)).toEqual(["Jordan is going too 💩"]);
  });

  it("puts a streak on a visit, and loses only that when it can't be worked out", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const yesterday = new Date(Date.now() - 86_400_000).toISOString();
    const old = await send(riley);
    await call(`/v1/drops/${old}/reactions`, { token: jordan.token, body: { emoji: "🔥" } });
    await env.DB.prepare("UPDATE drops SET at = ?1, day = ?2 WHERE id = ?3").bind(yesterday, yesterday.slice(0, 10), old).run();
    await call(`/v1/drops/${old}/play`, { method: "DELETE", token: riley.token });
    const [pushes] = await listen(riley);
    const one = await poop(riley);
    await away(one);
    await leave(await visit(jordan, one.drop));
    expect(said(pushes)).toEqual(["🚪 Jordan came to keep you company.\n🔥 2-day streak with Jordan!"]);
    const broken = { ...pushEnv, DB: new Proxy(env.DB, { get: (db, key) => key === "prepare" ? (sql: string) => { if (sql.includes("MAX(answered)")) throw new Error("no streaks"); return db.prepare(sql); } : (db as any)[key].bind(db) }) } as Env;
    expect((await call(`/v1/drops/${one.drop}/reactions`, { token: jordan.token, body: { emoji: "🙌" }, env: broken })).status).toBe(201);
    expect(said(pushes)[1]).toBe("Jordan 🙌 your 💩");
  });

  it("says a pal is going too, once, and never to somebody they left out", async () => {
    const [riley, jordan, sam] = await people("Riley", "Jordan", "Sam");
    await palUp(riley, jordan);
    await palUp(riley, sam);
    const [pushes] = await listen(riley);
    const one = await poop(riley);
    await away(one);
    const two = await visit(jordan, one.drop);
    await send(jordan, { with: one.drop, line: 0 }, pushEnv);
    expect(pushes.map((push) => push.aps.alert.title)).toEqual(["Poopalz", "Jordan is going too 💩"]);
    expect(two.closed).toBe(false);
    // Sam has another pal, and tells only them.
    const ari = await account("Ari");
    await palUp(sam, ari);
    await send(sam, { too: one.drop, to: [ari.id] }, pushEnv);
    expect(pushes).toHaveLength(2);
    // From the feed, hours later.
    await call(`/v1/drops/${one.drop}/play`, { method: "DELETE", token: riley.token });
    const next = await send(riley);
    await call(`/v1/drops/${next}/play`, { method: "DELETE", token: riley.token });
    await call("/v1/drops", { token: sam.token, body: { type: "coffee", to: "all", too: next, line: 1 }, env: pushEnv });
    expect(pushes.at(-1).aps.alert.title).toBe("Sam is going too ☕️");
  });

  it("puts a streak that went up on the push for what did it, once a day", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const old = await send(riley);
    await call(`/v1/drops/${old}/reactions`, { token: jordan.token, body: { emoji: "🔥" } });
    const yesterday = new Date(Date.now() - 86_400_000).toISOString();
    await env.DB.prepare("UPDATE drops SET at = ?1, day = ?2 WHERE id = ?3").bind(yesterday, yesterday.slice(0, 10), old).run();
    await call(`/v1/drops/${old}/play`, { method: "DELETE", token: riley.token });
    const [pushes] = await listen(riley);
    for (const emoji of ["🙌", "👏"]) {
      const drop = await send(riley);
      await call(`/v1/drops/${drop}/reactions`, { token: jordan.token, body: { emoji }, env: pushEnv });
    }
    expect(said(pushes)[0]).toBe("Jordan 🙌 your 💩\n🔥 2-day streak with Jordan!");
    expect(said(pushes)[1]).not.toContain("🔥");
  });

  it("drops a reaction in on whoever is still going, and only pushes when they aren't there to see it", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    await call("/v1/devices", { token: riley.token, body: { apnsToken: "dd".repeat(32), environment: "sandbox" } });
    const pushes: string[] = [];
    vi.spyOn(globalThis, "fetch").mockImplementation(async (_, init) => {
      pushes.push(JSON.parse(String(init?.body)).aps.alert.body);
      return new Response(null, { status: 200 });
    });
    const react = (drop: string, emoji: string, more = {}) => call(`/v1/drops/${drop}/reactions`, { token: jordan.token, body: { emoji, ...more }, env: pushEnv });

    const one = await poop(riley);
    await react(one.drop, "🦄");
    expect(await one.wait("react")).toEqual({ t: "react", name: "Jordan", emoji: "🦄", at: expect.any(String) });
    // From in there it's flying already.
    await react(one.drop, "🔥", { thrown: true });
    expect(pushes).toEqual([]);
    one.say({ t: "bye" });
    await soon(async () => expect(await looOf(riley)).toBeUndefined());
    await react(one.drop, "💪");
    expect(pushes).toEqual([]); // They saw the first one.

    const next = await send(riley);
    await react(next, "👏");
    await react(next, "😂");
    expect(pushes).toEqual(["Jordan 👏 your 💩"]);
    expect(one.got("react")).toHaveLength(1);
  });

  it("is everybody told who isn't looking at that loo", async () => {
    const [riley, jordan, sam, kim] = await people("Riley", "Jordan", "Sam", "Kim");
    for (const pal of [riley, sam, kim]) await palUp(jordan, pal);
    await palUp(riley, sam);
    const sent: Array<{ to: string; liveDropId?: string }> = [];
    vi.spyOn(globalThis, "fetch").mockImplementation(async (url, init) => {
      sent.push({ to: [riley, sam, kim][Number(String(url).slice(-1))].name, liveDropId: JSON.parse(String(init?.body)).liveDropId });
      return new Response(null, { status: 200 });
    });
    for (const [i, who] of [riley, sam, kim].entries()) await call("/v1/devices", { token: who.token, body: { apnsToken: `cd${i}`.padStart(64, "0") }, env: pushEnv });
    const one = await poop(riley);
    const asleep = await enter(sam, one.drop);
    asleep.socket.close();
    await soon(() => expect(one.others).toEqual(["Sam asleep"]));
    await send(jordan, {}, pushEnv);
    // Riley is looking. Sam was, and was told about Riley's, so an old build can join that. Kim wasn't.
    expect(sent.sort((a, b) => a.to.localeCompare(b.to))).toEqual([{ to: "Kim", liveDropId: undefined }, { to: "Sam", liveDropId: one.drop }]);
  });
});
