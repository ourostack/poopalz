import { createExecutionContext, runDurableObjectAlarm, runInDurableObject, waitOnExecutionContext } from "cloudflare:test";
import { afterEach, beforeAll, describe, expect, it, vi } from "vitest";
import worker, { type Env } from "../src/index";
import { resetJwtCache } from "../src/push";
import { account, call, env, freshIp, makeP8, palUp, type TestAccount } from "./helpers";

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
    await vi.waitFor(() => expect(this.got(t).length).toBeGreaterThanOrEqual(count));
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

async function knock(who: TestAccount, dropId: string, query = "loo=anyone"): Promise<Response> {
  const exec = createExecutionContext();
  const headers = { upgrade: "websocket", "cf-connecting-ip": freshIp(), authorization: `Bearer ${who.token}` };
  const res = await worker.fetch(new Request(`https://api.poopalz.test/v1/drops/${dropId}/play?${query}`, { headers }), env, exec);
  await waitOnExecutionContext(exec);
  return res;
}
async function enter(who: TestAccount, dropId: string, query?: string): Promise<Phone> {
  const res = await knock(who, dropId, query);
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
const change = (loo: string, how: (it: any) => void) => runInDurableObject(room(loo) as any, how as any);
const people = (...names: string[]) => Promise.all(names.map((name) => account(name)));
/** Pals in a line: each knows the next. */
async function chain(...names: string[]) {
  const all = await people(...names);
  for (let i = 1; i < all.length; i++) await palUp(all[i - 1], all[i]);
  return all;
}

describe("who ends up where", () => {
  it("puts pals who go at the same time in one loo", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const one = await poop(riley, { type: "pizza" });
    expect(one.others).toEqual([]);
    const two = await poop(jordan, { type: "spicy" });
    expect(two.others).toEqual(["Riley pizza"]);
    await vi.waitFor(() => expect(one.others).toEqual(["Jordan spicy"]));
  });

  it("does it when they send at the very same moment", async () => {
    for (let i = 0; i < 5; i++) {
      const pair = await chain("Riley", "Jordan");
      const drops = await Promise.all(pair.map((who) => send(who)));
      const phones = await Promise.all(pair.map((who, n) => enter(who, drops[n])));
      await vi.waitFor(() => expect(phones.map((phone) => phone.others)).toEqual([["Jordan goodOl"], ["Riley goodOl"]]));
    }
  });

  it("says nobody is there until their phone is", async () => {
    const [riley, jordan, sam] = await chain("Riley", "Jordan", "Sam");
    const one = await poop(riley);
    const id = await send(jordan);
    expect(one.others).toEqual([]);
    expect((await knock(sam, id)).status).toBe(409);
    await enter(jordan, id);
    await vi.waitFor(() => expect(one.others).toHaveLength(1));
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

  it("gives you your own when a pal didn't tell you, you didn't tell them, or yours went late", async () => {
    const [riley, jordan, sam] = await people("Riley", "Jordan", "Sam");
    await palUp(riley, jordan);
    await palUp(riley, sam);
    await poop(riley, { to: [sam.id] });
    expect((await poop(jordan)).others).toEqual([]);
    expect((await poop(sam, { to: [riley.id] })).others).toEqual(["Riley goodOl"]);
    const [a, b] = await chain("A", "B");
    await poop(a);
    await send(b, { at: new Date().toISOString() });
    expect(await looOf(b)).toBeUndefined();
  });

  it("lets a pal in on any drop there, to the same loo", async () => {
    const [riley, jordan, sam] = await chain("Riley", "Jordan", "Sam");
    const one = await poop(riley, { type: "pizza" });
    const two = await poop(jordan, { type: "spicy" });
    const visitor = await enter(sam, two.drop);
    // Sam only knows Jordan.
    expect(visitor.others).toEqual(["Jordan's pal pooping", "Jordan spicy"]);
    await vi.waitFor(() => expect(one.others).toEqual(["Jordan spicy", "Jordan's pal"]));
    expect(JSON.stringify(visitor.heard)).not.toMatch(/Riley|pizza/);
    expect(JSON.stringify(one.heard)).not.toContain("Sam");
  });

  it("never says a pal is there with a poo they didn't tell you about", async () => {
    const [riley, jordan, sam] = await people("Riley", "Jordan", "Sam");
    for (const [a, b] of [[riley, jordan], [riley, sam], [jordan, sam]]) await palUp(a, b);
    await poop(riley);
    await poop(jordan, { to: [riley.id] });
    const third = await poop(sam);
    expect(third.others).toEqual(["Riley goodOl", "somebody pooping"]);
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
    await vi.waitFor(() => expect(host.here.map((one) => one.hue)).toEqual([0, 1, 2, 3]));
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
    await vi.waitFor(() => expect(one.others).toEqual(["Jordan goodOl"]));
  });

  it("parts them when it happens in there, and lets the one who goes start again", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const one = await poop(riley);
    const two = await poop(jordan);
    await call("/v1/blocks", { token: riley.token, body: { id: jordan.id } });
    await vi.waitFor(() => expect(two.closed).toBe(true));
    // Their own poo isn't over: the phone comes back to a loo of its own.
    expect(two.got("over")).toEqual([]);
    expect((await enter(jordan, two.drop)).others).toEqual([]);
    await vi.waitFor(() => expect(one.others).toEqual([]));
  });

  it("parts them in a third person's loo", async () => {
    const [host, a, b] = await people("Host", "A", "B");
    for (const [x, y] of [[host, a], [host, b], [a, b]]) await palUp(x, y);
    const one = await poop(host);
    await enter(a, one.drop);
    const out = await enter(b, one.drop);
    await call(`/v1/pals/${b.id}`, { method: "DELETE", token: a.token });
    await out.wait("over");
    await vi.waitFor(() => expect(one.others).toEqual(["A"]));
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
    await vi.waitFor(() => expect(one.others).toHaveLength(2));
    const { seat } = one.here.find((face) => face.pal === "Jordan");
    expect((await call("/v1/blocks", { token: riley.token, body: { seat, report: true } })).status).toBe(201);
    await three.wait("over");
    await vi.waitFor(() => expect(one.others).toEqual(["Jordan goodOl"]));
    const row = await env.DB.prepare("SELECT reported_at FROM blocks WHERE account_id = ?1 AND blocked_id = ?2").bind(riley.id, sam.id).first<{ reported_at: string }>();
    expect(row?.reported_at).toBeTruthy();
    // An empty seat, your own, or no loo at all is nobody.
    for (const [who, at] of [[riley, seat], [riley, 0], [sam, 0]] as const) expect((await call("/v1/blocks", { token: who.token, body: { seat: at } })).status).toBe(400);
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

describe("falling asleep and leaving", () => {
  it("goes on when the first one flushes, and ends when nobody pooping is left", async () => {
    const [riley, jordan, sam] = await chain("Riley", "Jordan", "Sam");
    const [one, two] = [await poop(riley), await poop(jordan)];
    const three = await enter(sam, two.drop);
    one.say({ t: "bye" });
    await vi.waitFor(() => expect(two.others).toEqual(["Sam"]));
    expect(two.got("over")).toEqual([]);
    const loo = (await looOf(jordan))!;
    two.say({ t: "bye" });
    await three.wait("over");
    await vi.waitFor(async () => expect((await env.DB.prepare("SELECT COUNT(*) AS n FROM here WHERE loo = ?1").bind(loo).first<{ n: number }>())!.n).toBe(0));
    expect(await runInDurableObject(room(loo), async (_room, state) => (await state.storage.list()).size)).toBe(0);
  });

  it("keeps a pocketed phone's place, and lets pals in meanwhile", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const one = await poop(riley);
    one.socket.close();
    let pal!: Phone;
    await vi.waitFor(async () => {
      pal = await enter(jordan, one.drop);
      expect(pal.others).toEqual(["Riley goodOl asleep"]);
    });
    await runDurableObjectAlarm(room((await looOf(riley))!));
    expect(pal.got("over")).toEqual([]);
    const back = await enter(riley, one.drop);
    expect(back.hi.you).toBe(0);
    await vi.waitFor(() => expect(pal.others).toEqual(["Riley goodOl"]));
  });

  it("closes once they've been asleep long enough", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const one = await poop(riley);
    const pal = await enter(jordan, one.drop);
    const loo = (await looOf(riley))!;
    one.socket.close();
    await vi.waitFor(() => expect(pal.others).toEqual(["Riley goodOl asleep"]));
    await change(loo, (it) => { it.loo.people[0].left -= 600_000; });
    await runDurableObjectAlarm(room(loo));
    await pal.wait("over");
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
    await vi.waitFor(async () => expect(await looOf(jordan)).toBeUndefined());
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
    await first.wait("over");
    await vi.waitFor(() => expect(one.others).toEqual([]));
  });

  it("forgets somebody who deletes their account", async () => {
    const [riley, jordan] = await chain("Riley", "Jordan");
    const [one, two] = [await poop(riley), await poop(jordan)];
    expect((await call("/v1/me", { method: "DELETE", token: riley.token })).status).toBe(200);
    await vi.waitFor(() => expect(two.others).toEqual([]));
    expect(one.closed).toBe(true);
    expect(await looOf(riley)).toBeUndefined();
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
    await vi.waitFor(() => expect(one.others).toEqual(["Sam asleep"]));
    await send(jordan, {}, pushEnv);
    // Riley is looking. Sam was, and was told about Riley's, so an old build can join that. Kim wasn't.
    expect(sent.sort((a, b) => a.to.localeCompare(b.to))).toEqual([{ to: "Kim", liveDropId: undefined }, { to: "Sam", liveDropId: one.drop }]);
  });
});
