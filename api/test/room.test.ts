import { createExecutionContext, runDurableObjectAlarm, runInDurableObject, waitOnExecutionContext } from "cloudflare:test";
import { afterEach, beforeAll, describe, expect, it, vi } from "vitest";
import worker, { type Env } from "../src/index";
import { resetJwtCache } from "../src/push";
import { account, call, drop, env, freshIp, makeP8, palUp, type TestAccount } from "./helpers";

// The live screen of a drop: who gets in, what passes between the phones, and how it ends.

/** One phone on a drop's live screen, and everything it has heard. */
class Phone {
  heard: any[] = [];
  closed = false;
  constructor(public socket: WebSocket) {
    socket.accept();
    socket.addEventListener("message", (event) => { this.heard.push(JSON.parse(String(event.data))); });
    socket.addEventListener("close", () => { this.closed = true; });
  }
  say(message: unknown) { this.socket.send(JSON.stringify(message)); }
  put(thing: object = {}, chucked = false) { this.say({ t: "put", thing: poo(thing), chucked }); }
  got(t: string) { return this.heard.filter((m) => m.t === t); }
  /** Waits for the nth message of a kind. */
  async wait(t: string, count = 1) {
    await vi.waitFor(() => expect(this.got(t).length).toBeGreaterThanOrEqual(count));
    return this.got(t)[count - 1];
  }
}

const poo = (over: object = {}) => ({ id: "0a1b2c3d", kind: "goodOl", n: 1, by: 0, x: 0.5, y: 0.5, vx: 0, vy: -1, held: false, age: 0, ...over });

async function knock(who: TestAccount | null, dropId: string): Promise<Response> {
  const exec = createExecutionContext();
  const headers: Record<string, string> = { upgrade: "websocket", "cf-connecting-ip": freshIp() };
  if (who) headers.authorization = `Bearer ${who.token}`;
  const res = await worker.fetch(new Request(`https://api.poopalz.test/v1/drops/${dropId}/play`, { headers }), env, exec);
  await waitOnExecutionContext(exec);
  return res;
}

async function enter(who: TestAccount, dropId: string): Promise<Phone> {
  const res = await knock(who, dropId);
  expect(res.status).toBe(101);
  const phone = new Phone(res.webSocket!);
  await phone.wait("hi");
  return phone;
}

const refusal = async (res: Response) => [res.status, ((await res.json()) as any).error.code];
const counted = async (name: string) => (await env.DB.prepare("SELECT SUM(count) AS n FROM event_counts WHERE name = ?1").bind(name).first<{ n: number | null }>())?.n ?? 0;

/** Riley, whose pals are Jordan and Sam, who don't know each other. */
async function party() {
  const [riley, jordan, sam] = [await account("Riley"), await account("Jordan"), await account("Sam")];
  await palUp(riley, jordan);
  await palUp(riley, sam);
  return { riley, jordan, sam };
}

describe("who gets in", () => {
  it("lets in the pals it was sent to, while the sender is there", async () => {
    const { riley, jordan, sam } = await party();
    const { id } = await drop(riley, "pizza", [jordan.id]);
    expect(await refusal(await knock(jordan, id))).toEqual([409, "not_there"]);
    const host = await enter(riley, id);
    const pal = await enter(jordan, id);
    expect(pal.got("hi")[0]).toEqual({ t: "hi", you: 1, kind: "pizza", people: [{ seat: 0, name: "Riley" }] });
    expect(await host.wait("came")).toEqual({ t: "came", seat: 1, name: "Jordan" });
    // Sam is a pal but wasn't told, and a stranger is a stranger.
    expect(await refusal(await knock(sam, id))).toEqual([404, "drop_not_found"]);
    expect(await refusal(await knock(await account("Nobody"), id))).toEqual([404, "drop_not_found"]);
    expect(await refusal(await knock(null, id))).toEqual([401, "unauthorized"]);
    expect((await call(`/v1/drops/${id}/play`, { token: jordan.token })).status).toBe(426);
  });

  it("keeps out somebody who was told and then blocked, and sends them out if they're in", async () => {
    const { riley, jordan } = await party();
    const { id } = await drop(riley);
    await enter(riley, id);
    const pal = await enter(jordan, id);
    expect((await call("/v1/blocks", { token: riley.token, body: { id: jordan.id } })).status).toBe(201);
    await pal.wait("over");
    await vi.waitFor(() => expect(pal.closed).toBe(true));
    expect(await refusal(await knock(jordan, id))).toEqual([404, "drop_not_found"]);
  });

  it("names people only to their own pals", async () => {
    const { riley, jordan, sam } = await party();
    const { id } = await drop(riley);
    const host = await enter(riley, id);
    const [first, second] = [await enter(jordan, id), await enter(sam, id)];
    expect(second.got("hi")[0].people).toEqual([{ seat: 0, name: "Riley" }, { seat: 1 }]);
    expect(await first.wait("came")).toEqual({ t: "came", seat: 2 });
    expect(await host.wait("came", 2)).toEqual({ t: "came", seat: 2, name: "Sam" });
    expect(JSON.stringify([first.heard, second.heard])).not.toContain(jordan.id);
  });
});

describe("the play", () => {
  it("reaches everybody else, stamped with who really did it", async () => {
    const { riley, jordan, sam } = await party();
    const { id } = await drop(riley);
    const [host, first, second] = [await enter(riley, id), await enter(jordan, id), await enter(sam, id)];
    first.put({ by: 0, x: 0.25 }, true);
    expect(await host.wait("put")).toEqual({ t: "put", thing: poo({ by: 1, x: 0.25 }) });
    await second.wait("put");
    host.put({ n: 2, vx: 3 });
    expect((await first.wait("put")).thing).toEqual(poo({ n: 2, vx: 3 }));
    expect(host.got("put")).toHaveLength(1);
  });

  it("hands what's there to somebody who comes in, and only to them", async () => {
    const { riley, jordan, sam } = await party();
    const { id } = await drop(riley);
    const [host, first, second] = [await enter(riley, id), await enter(jordan, id), await enter(sam, id)];
    host.say({ t: "all", to: 2, things: [poo({ by: 1, age: 4.5 }), poo({ id: "<b>hi</b>" })] });
    expect(await second.wait("all")).toEqual({ t: "all", things: [poo({ by: 1, age: 4.5 })] });
    expect(first.got("all")).toEqual([]);
  });

  it("carries nothing anybody typed", async () => {
    const { riley, jordan } = await party();
    const { id } = await drop(riley);
    const [host, pal] = [await enter(riley, id), await enter(jordan, id)];
    pal.socket.send("hello");
    pal.socket.send("null");
    pal.say({ t: "chat", text: "hello" });
    pal.put({ id: "hello!!!" });
    pal.put({ kind: "hello" });
    pal.put({ x: "hello" });
    pal.put({ x: 7 });
    pal.put({ note: "hello", x: 0.75 });
    expect((await host.wait("put")).thing).toEqual(poo({ by: 1, x: 0.75 }));
    expect(host.got("put")).toHaveLength(1);
    expect(JSON.stringify(host.heard)).not.toContain("hello");
  });

  it("is never stored, and counts how much without who", async () => {
    const { riley, jordan, sam } = await party();
    const before = await Promise.all(["drop_had_a_pal_in", "chucked_by_pal", "chucked_by_sender"].map(counted));
    const { id } = await drop(riley);
    const [host, pal] = [await enter(riley, id), await enter(jordan, id)];
    await enter(sam, id);
    for (let n = 1; n <= 3; n++) pal.put({ n }, true);
    pal.put({ n: 4 }); // a fling
    host.put({ n: 5 }, true);
    await host.wait("put", 4);
    await pal.wait("put");
    expect(await runInDurableObject(env.ROOMS.getByName(id), async (_room, state) => [...(await state.storage.list()).keys()])).toEqual(["visited"]);
    host.say({ t: "bye" });
    await pal.wait("over");
    await vi.waitFor(async () => {
      const after = await Promise.all(["drop_had_a_pal_in", "chucked_by_pal", "chucked_by_sender"].map(counted));
      expect(after.map((n, i) => n - before[i])).toEqual([1, 3, 1]);
    });
    expect(await runInDurableObject(env.ROOMS.getByName(id), async (_room, state) => (await state.storage.list()).size)).toBe(0);
  });
});

describe("how it ends", () => {
  it("ends for everybody when the sender leaves", async () => {
    const { riley, jordan } = await party();
    const { id } = await drop(riley);
    const [host, pal] = [await enter(riley, id), await enter(jordan, id)];
    host.say({ t: "bye" });
    await pal.wait("over");
    await vi.waitFor(() => expect(pal.closed).toBe(true));
    expect(await refusal(await knock(jordan, id))).toEqual([409, "not_there"]);
  });

  it("goes on when a pal leaves", async () => {
    const { riley, jordan } = await party();
    const { id } = await drop(riley);
    const [host, pal] = [await enter(riley, id), await enter(jordan, id)];
    pal.say({ t: "bye" });
    expect(await host.wait("left")).toEqual({ t: "left", seat: 1 });
    expect(host.got("over")).toEqual([]);
    await enter(jordan, id);
  });

  it("waits for a sender whose connection dropped, and carries on when they're back", async () => {
    const { riley, jordan } = await party();
    const { id } = await drop(riley);
    const [host, pal] = [await enter(riley, id), await enter(jordan, id)];
    host.socket.close();
    await vi.waitFor(async () => expect((await knock(jordan, id)).status).toBe(409));
    const back = await enter(riley, id);
    expect(back.got("hi")[0]).toMatchObject({ you: 0, people: [{ seat: 1, name: "Jordan" }] });
    expect(await pal.wait("came")).toEqual({ t: "came", seat: 0, name: "Riley" });
    await runDurableObjectAlarm(env.ROOMS.getByName(id));
    expect(pal.got("over")).toEqual([]);
    pal.put();
    await back.wait("put");
  });

  it("ends cleanly when they don't come back", async () => {
    const { riley, jordan } = await party();
    const { id } = await drop(riley);
    const [host, pal] = [await enter(riley, id), await enter(jordan, id)];
    host.socket.close();
    await vi.waitFor(async () => expect((await knock(jordan, id)).status).toBe(409));
    expect(await runDurableObjectAlarm(env.ROOMS.getByName(id))).toBe(true);
    await pal.wait("over");
  });

  it("gives a pal who reconnects their own seat back", async () => {
    const { riley, jordan, sam } = await party();
    const { id } = await drop(riley);
    const host = await enter(riley, id);
    const first = await enter(jordan, id);
    await enter(sam, id);
    const again = await enter(jordan, id);
    expect(again.got("hi")[0].you).toBe(1);
    await vi.waitFor(() => expect(first.closed).toBe(true));
    expect(host.got("left")).toEqual([]);
  });
});

describe("me too", () => {
  let pushEnv: Env;
  let sent: Array<{ to: string; dropId: string; liveDropId?: string }>;
  let phones = 0;
  const registered = new Map<string, string>();
  beforeAll(async () => {
    pushEnv = { ...env, APNS_KEY_P8: (await makeP8()).pem, APNS_KEY_ID: "HR6Z29AZ4T", APNS_TEAM_ID: "743GT2AJ24" };
  });
  afterEach(() => {
    vi.restoreAllMocks();
    resetJwtCache();
  });

  const listen = async (...people: TestAccount[]) => {
    sent = [];
    vi.spyOn(globalThis, "fetch").mockImplementation(async (url, init) => {
      const { dropId, liveDropId } = JSON.parse(String(init?.body));
      sent.push({ to: registered.get(String(url).split("/").pop()!)!, dropId, ...(liveDropId && { liveDropId }) });
      return new Response(null, { status: 200 });
    });
    for (const who of people) {
      const apnsToken = `ab${++phones}`.padStart(64, "0");
      registered.set(apnsToken, who.name);
      await call("/v1/devices", { token: who.token, body: { apnsToken }, env: pushEnv });
    }
  };
  const meToo = async (who: TestAccount, live: string) =>
    (await call("/v1/drops", { token: who.token, body: { type: "spicy", to: "all", with: live }, env: pushEnv }));

  it("lands on everybody's screen who was told, and pushes only to those who aren't there", async () => {
    const { riley, jordan, sam } = await party();
    const [alex, kim] = [await account("Alex"), await account("Kim")];
    for (const pal of [riley, kim]) await palUp(alex, pal); // Alex knows Riley, not Jordan.
    await palUp(jordan, kim);
    await palUp(jordan, sam);
    await listen(riley, jordan, sam, alex, kim);
    const { id } = await drop(riley, "pizza");
    const [host, pal, stranger] = [await enter(riley, id), await enter(jordan, id), await enter(alex, id)];

    const res = await meToo(jordan, id);
    expect(res.status).toBe(201);
    const landed = { t: "too", seat: 1, name: "Jordan", kind: "spicy" };
    expect(await host.wait("too")).toEqual(landed);
    expect(await pal.wait("too")).toEqual(landed);
    expect(stranger.got("too")).toEqual([]);

    const mine = res.body.drop.id;
    // Sam was told about both, so tapping opens Riley's screen. Kim wasn't told about Riley's.
    expect(sent.sort((a, b) => a.to.localeCompare(b.to))).toEqual([{ to: "Kim", dropId: mine }, { to: "Sam", dropId: mine, liveDropId: id }]);
    const feed = await call("/v1/feed", { token: riley.token });
    expect(feed.body.items.map((item: any) => item.type)).toContain("spicy");
  });

  it("is an ordinary drop when they aren't on that screen, or were never told about it", async () => {
    const { riley, jordan, sam } = await party();
    await listen(riley);
    const { id } = await drop(riley, "pizza", [jordan.id]);
    const host = await enter(riley, id);
    for (const who of [jordan, sam]) expect((await meToo(who, id)).status).toBe(201);
    expect((await meToo(riley, id)).status).toBe(201);
    expect(sent.map((push) => [push.to, push.liveDropId])).toEqual([["Riley", undefined], ["Riley", undefined]]);
    expect(host.got("too")).toEqual([]);
    expect((await call("/v1/drops", { token: jordan.token, body: { type: "spicy", to: "all", with: 7 } })).status).toBe(400);
  });
});
