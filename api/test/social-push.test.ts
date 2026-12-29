import { runDurableObjectAlarm, runInDurableObject } from "cloudflare:test";
import { afterEach, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import type { Env } from "../src/env";
import { sha256Hex } from "../src/http";
import { resetJwtCache } from "../src/push";
import worker from "../src/index";
import source from "../src/index.ts?raw";
import { account, call, drop, env, makeP8, palUp, type TestAccount } from "./helpers";

// Whatever one person does to another, the other person's phone hears about it: at once when it can get pushes, and
// when it registers if it couldn't yet. It once didn't: a pal joined six minutes before the
// inviter was asked about notifications, and nothing ever reached them.

let pushEnv: Env;
let sent: string[];
/** Every try, taken or not: which phone, and what it takes the place of. */
let tries: { phone: string; replaces: string | null; until: string | null }[];
let answer: () => Response;

beforeAll(async () => {
  pushEnv = { ...env, APNS_KEY_P8: (await makeP8()).pem, APNS_KEY_ID: "HR6Z29AZ4T", APNS_TEAM_ID: "743GT2AJ24" };
});
beforeEach(() => {
  sent = [];
  tries = [];
  answer = () => new Response(null, { status: 200 });
  vi.spyOn(globalThis, "fetch").mockImplementation(async (url, init) => {
    tries.push({ phone: String(url).split("/").pop()!, replaces: new Headers(init?.headers).get("apns-collapse-id"), until: new Headers(init?.headers).get("apns-expiration") });
    const res = answer();
    if (res.ok) sent.push(JSON.parse(String(init?.body)).aps.alert.body);
    return res;
  });
});
afterEach(() => {
  vi.restoreAllMocks();
  resetJwtCache();
});

const post = async (who: TestAccount, path: string, body: unknown = {}) => {
  const res = await call(path, { token: who.token, body, env: pushEnv });
  expect(res.status).toBeLessThan(300);
  return res;
};
let phones = 0;
const allowPushes = (who: TestAccount) => post(who, "/v1/devices", { apnsToken: (++phones).toString(16).padStart(64, "0"), environment: "production" });

const LOCKED = { "0123456789abcdef": "x".repeat(40) };
const setDetails = (who: TestAccount, dropId: string, to: unknown) => call(`/v1/drops/${dropId}/details`, { method: "PUT", token: who.token, body: { to }, env: pushEnv });
const showDetails = async (ari: TestAccount, sam: TestAccount, theirs: { id: string }) => expect((await setDetails(sam, theirs.id, { [ari.id]: LOCKED })).body).toEqual({ shown: [ari.id] });

/** Each thing Sam can do that Ari should hear about: what has to be true first, the request, and Ari's push. */
const EVENTS: Array<{ what: string; route: string; before?: (ari: TestAccount, sam: TestAccount) => Promise<unknown>; act: (ari: TestAccount, sam: TestAccount, ready: any) => Promise<unknown>; says: string }> = [
  { what: "joins from Ari's link", route: "POST /v1/pals", act: (ari, sam) => post(sam, "/v1/pals", { inviteCode: ari.inviteCode }), says: "Sam said yes" },
  {
    what: "joins from an invite made for Sam", route: "POST /v1/pals",
    before: async (ari) => (await post(ari, "/v1/invites")).body.invite.code,
    act: (_ari, sam, code) => post(sam, "/v1/pals", { inviteCode: code }), says: "Sam said yes",
  },
  { what: "asks by handle", route: "POST /v1/requests", act: (ari, sam) => post(sam, "/v1/requests", { handle: ari.handle }), says: "Sam wants to be your pal" },
  {
    what: "says yes to Ari's ask", route: "POST /v1/requests/:id/accept",
    before: (ari, sam) => post(ari, "/v1/requests", { handle: sam.handle }),
    act: (ari, sam) => post(sam, `/v1/requests/${ari.id}/accept`), says: "Sam said yes",
  },
  { what: "drops one", route: "POST /v1/drops", before: palUp, act: (_ari, sam) => drop(sam, "stanky", "all", pushEnv), says: "Sam has cleared the room" },
  {
    what: "reacts", route: "POST /v1/drops/:id/reactions",
    before: async (ari, sam) => { await palUp(ari, sam); return drop(ari); },
    act: (_ari, sam, mine) => post(sam, `/v1/drops/${mine.id}/reactions`, { emoji: "🙌" }), says: "Sam 🙌 your 💩",
  },
  {
    what: "shows how it went", route: "PUT /v1/drops/:id/details",
    before: async (ari, sam) => { await palUp(ari, sam); return drop(sam); },
    act: showDetails, says: "Sam shared some details",
  },
];

/** Routes that change something but tell nobody, each on purpose. */
const QUIET = [
  "POST /v1/app/challenge", "POST /v1/app/keys", // showing it's the real app
  "POST /v1/signin", "POST /v1/signin/code", "POST /v1/signin/email", "DELETE /v1/session", "POST /v1/accounts", "PATCH /v1/me", "DELETE /v1/me", "PUT /v1/log", "DELETE /v1/log",
  "POST /v1/devices", "DELETE /v1/devices/:id", "POST /v1/invites", "POST /v1/invites/:id/sent", "DELETE /v1/invites/:id", "POST /v1/me/invite-code",
  "DELETE /v1/requests/:id", // turning someone down
  "POST /v1/pals/find", "DELETE /v1/suggestions/:id",
  "PATCH /v1/pals/:id", "DELETE /v1/pals/:id", "POST /v1/blocks", // muting, removing and blocking
  "POST /v1/events", "POST /v1/diagnostics", "DELETE /v1/drops/:id/reactions", "DELETE /v1/drops/:id/play",
  "PUT /v1/bowl/key", // a key for pals to lock things with
  "POST /v1/drops/:id/pictures", // the reaction it goes on is what they hear about
];

describe("the other person hears about it", () => {
  it.each(EVENTS)("at once, when Sam $what", async ({ before, act, says }) => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    const ready = await before?.(ari, sam);
    await allowPushes(ari);
    await act(ari, sam, ready);
    expect(sent).toEqual([expect.stringContaining(says)]);
    await allowPushes(ari);
    expect(sent).toHaveLength(1);
  });

  it.each(EVENTS)("once Ari allows notifications, when Sam $what before that", async ({ before, act, says }) => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    const ready = await before?.(ari, sam);
    await act(ari, sam, ready);
    expect(sent).toEqual([]);
    await allowPushes(ari);
    expect(sent).toEqual([expect.stringContaining(says)]);
    await allowPushes(ari);
    expect(sent).toHaveLength(1);
  });

  it("every route that changes something is in EVENTS, or in QUIET on purpose", () => {
    const routes = [...source.matchAll(/^ {2}\["(\w+)", \/\^(.+?)\$\/, /gm)]
      .filter(([, method]) => method !== "GET")
      .map(([, method, path]) => `${method} ${path.replaceAll("\\/", "/").replaceAll("([^/]+)", ":id")}`);
    expect(routes.length).toBeGreaterThan(20);
    const covered = new Set([...EVENTS.map((e) => e.route), ...QUIET]);
    expect(routes.filter((r) => !covered.has(r))).toEqual([]);
  });
});

describe("somebody you invited", () => {
  const signUp = async (name: string, kind: "email" | "phone", subject: string) => {
    const proof = `proof-${subject}`;
    await env.DB.prepare("INSERT INTO proofs (token_hash, kind, subject, expires_at) VALUES (?1, ?2, ?3, '2999-01-01T00:00:00.000Z')").bind(await sha256Hex(proof), kind, subject).run();
    return (await call<TestAccount>("/v1/accounts", { body: { name, proof }, env: pushEnv })).body;
  };

  it("has signed up: you hear so, and not who until they say yes", async () => {
    const ari = await account("Ari");
    await allowPushes(ari);
    await post(ari, "/v1/invites", { toHash: await sha256Hex("sam@example.com") });
    const sam = await signUp("Sam", "email", "sam@example.com");
    expect(sent).toEqual([expect.stringContaining("Somebody you invited")]);
    await post(sam, `/v1/requests/${ari.id}/accept`);
    expect(sent.slice(1)).toEqual([expect.stringContaining("Sam said yes")]);
    await signUp("Kim", "email", "kim@example.com");
    expect(sent).toHaveLength(2);
  });

  it("with the number you texted: you hear so just the same", async () => {
    const ari = await account("Ari");
    await allowPushes(ari);
    const { code } = (await call("/v1/invites", { token: ari.token, body: {} })).body.invite;
    await post(ari, `/v1/invites/${code}/sent`, { toPhoneHash: await sha256Hex("+15552010140") });
    await signUp("Lee", "phone", "+15552010141");
    expect(sent).toEqual([]);
    await signUp("Sam", "phone", "+15552010140");
    expect(sent).toEqual([expect.stringContaining("Somebody you invited")]);
  });
});

describe("how a pal's went", () => {
  it("is told once, however often it changes, comes back or goes to somebody else too", async () => {
    const [ari, sam, kim] = [await account("Ari"), await account("Sam"), await account("Kim")];
    for (const pal of [ari, kim]) await palUp(sam, pal);
    await allowPushes(ari);
    const { id } = await drop(sam);
    for (const to of [{ [ari.id]: LOCKED }, { [ari.id]: LOCKED }, {}, { [ari.id]: LOCKED, [kim.id]: LOCKED }]) await setDetails(sam, id, to);
    expect(sent).toHaveLength(1);
    await allowPushes(kim);
    expect(sent).toHaveLength(2);
  });

  it("isn't told once it's been taken back, or to somebody who muted them", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    const { id } = await drop(sam);
    await setDetails(sam, id, { [ari.id]: LOCKED });
    await setDetails(sam, id, {});
    await allowPushes(ari);
    await call(`/v1/pals/${sam.id}`, { method: "PATCH", token: ari.token, body: { muted: true } });
    await setDetails(sam, (await drop(sam)).id, { [ari.id]: LOCKED });
    expect(sent).toEqual([]);
  });

  it("is told after all, when it was taken back before they heard and then shown again", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    const { id } = await drop(sam);
    for (const to of [{ [ari.id]: LOCKED }, {}, { [ari.id]: LOCKED }]) await setDetails(sam, id, to);
    await allowPushes(ari);
    expect(sent).toEqual([expect.stringContaining("Sam")]);
  });

  it("isn't told by a push that was held before they muted them", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    await setDetails(sam, (await drop(sam)).id, { [ari.id]: LOCKED });
    await call(`/v1/pals/${sam.id}`, { method: "PATCH", token: ari.token, body: { muted: true } });
    await allowPushes(ari);
    expect(sent).toEqual([]);
  });
});

describe("the next one of each kind", () => {
  it.each(EVENTS.filter((e) => e.route !== "POST /v1/drops"))("says it differently, when somebody else $what", async ({ before, act }) => {
    const ari = await account("Ari");
    const next = async () => {
      const sam = await account("Sam");
      const ready = await before?.(ari, sam);
      await act(ari, sam, ready);
    };
    await allowPushes(ari);
    await next();
    await next();
    expect(sent).toHaveLength(2);
    expect(sent[1]).not.toBe(sent[0]);
  });
});

describe("what a phone missed", () => {
  it("is kept when Apple turns the push away, and sent next time the phone registers", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await allowPushes(ari);
    answer = () => new Response(JSON.stringify({ reason: "InternalServerError" }), { status: 500 });
    await post(sam, "/v1/pals", { inviteCode: ari.inviteCode });
    answer = () => new Response(null, { status: 200 });
    await allowPushes(ari);
    expect(sent).toEqual([expect.stringContaining("Sam said yes")]);
  });

  it("is the newest three things, never a pile", async () => {
    const ari = await account("Ari");
    for (const name of ["Al", "Bo", "Cy", "Di"]) {
      await post(await account(name), "/v1/pals", { inviteCode: ari.inviteCode });
      await new Promise((r) => setTimeout(r, 2));
    }
    await allowPushes(ari);
    expect(sent.map((s) => /\b(Al|Bo|Cy|Di)\b/.exec(s)?.[0])).toEqual(["Bo", "Cy", "Di"]);
  });

  it("is dropped after two days, when they part ways, when it's answered, and when they're muted", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await post(sam, "/v1/pals", { inviteCode: ari.inviteCode });
    await env.DB.prepare("UPDATE missed SET created_at = '2026-01-01T00:00:00.000Z' WHERE account_id = ?1").bind(ari.id).run();
    await allowPushes(ari);
    await call(`/v1/devices/${phones.toString(16).padStart(64, "0")}`, { method: "DELETE", token: ari.token });

    await drop(sam, "beer", "all", pushEnv);
    await call(`/v1/pals/${sam.id}`, { method: "DELETE", token: ari.token });

    const kim = await account("Kim");
    await post(kim, "/v1/requests", { handle: ari.handle });
    await post(ari, `/v1/requests/${kim.id}/accept`);
    await call(`/v1/pals/${kim.id}`, { method: "PATCH", token: ari.token, body: { muted: true } });
    await drop(kim, "beer", "all", pushEnv);

    sent = [];
    await allowPushes(ari);
    expect(sent).toEqual([]);
  });
});

describe("when it doesn't work the first time", () => {
  /** The first `times` answers are `bad`, and the rest are fine. */
  const failing = (times: number, bad: () => Response) => () => (times-- > 0 ? bad() : new Response(null, { status: 200 }));
  const busy = () => new Response(null, { status: 503 });
  /** Does `work` with a database whose first statement like `sql` fails. */
  const failingOnce = async (sql: string, work: () => Promise<unknown>) => {
    const usual = pushEnv;
    let left = 1;
    const prepare = (text: string) => {
      if (text.includes(sql) && left-- > 0) throw new Error("D1_ERROR: Network connection lost.");
      return env.DB.prepare(text);
    };
    pushEnv = { ...usual, DB: { prepare, batch: (all: D1PreparedStatement[]) => env.DB.batch(all) } as unknown as D1Database };
    try {
      await work();
    } finally {
      pushEnv = usual;
    }
    expect(left).toBeLessThan(1);
  };

  it.each(EVENTS)("Ari still hears, when Apple is busy as Sam $what", async ({ before, act, says }) => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    const ready = await before?.(ari, sam);
    await allowPushes(ari);
    answer = failing(1, busy);
    await act(ari, sam, ready);
    expect(sent).toEqual([expect.stringContaining(says)]);
    expect(tries).toHaveLength(2);
    expect(tries[0].replaces).toBeTruthy();
    expect(tries[1]).toEqual(tries[0]);
    await allowPushes(ari);
    expect(sent).toHaveLength(1);
  });

  it.each(EVENTS)("Ari still hears, when finding their phone fails as Sam $what", async ({ before, act, says }) => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    const ready = await before?.(ari, sam);
    await allowPushes(ari);
    await failingOnce("LEFT JOIN devices", () => act(ari, sam, ready));
    expect(sent).toEqual([expect.stringContaining(says)]);
  });

  it("tries again only for the phone Apple didn't answer for, and forgets one that's gone", async () => {
    const [ari, sam, kim, lee] = [await account("Ari"), await account("Sam"), await account("Kim"), await account("Lee")];
    for (const pal of [ari, kim, lee]) {
      await palUp(sam, pal);
      await allowPushes(pal);
    }
    const first = [() => new Response(null, { status: 200 }), () => new Response(JSON.stringify({ reason: "Unregistered" }), { status: 410 }), busy];
    answer = () => (first.shift() ?? (() => new Response(null, { status: 200 })))();
    await drop(sam, "beer", "all", pushEnv);
    expect(tries).toHaveLength(4);
    expect(tries[3]).toEqual(tries[2]);
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM devices WHERE apns_token = ?1").bind(tries[1].phone).first<number>("n")).toBe(0);
  });

  it("gives up after a few, and keeps it for when the app is opened", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    await allowPushes(ari);
    answer = busy;
    await drop(sam, "stanky", "all", pushEnv);
    expect(tries).toHaveLength(4);
    answer = () => new Response(null, { status: 200 });
    await allowPushes(ari);
    expect(sent).toEqual([expect.stringContaining("Sam has cleared the room")]);
  });

  it("a reaction is told even when the streak can't be saved, and the streak is saved after", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    const mine = await drop(ari);
    await allowPushes(ari);
    await failingOnce("INSERT OR IGNORE INTO answers", () => post(sam, `/v1/drops/${mine.id}/reactions`, { emoji: "🙌" }));
    expect(sent).toEqual([expect.stringContaining("Sam 🙌 your 💩")]);
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM answers WHERE drop_id = ?1").bind(mine.id).first<number>("n")).toBe(1);
  });

  it("a 🚨 whose landing fails hasn't landed, so sending it again tells whoever answered it", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    await allowPushes(ari);
    const brewing = await drop(sam, "warning", "all", pushEnv);
    await post(ari, `/v1/drops/${brewing.id}/reactions`, { emoji: "🙌" });
    sent = [];
    const land = () => call("/v1/drops", { token: sam.token, body: { type: "stanky", to: [], line: 0, brewed: brewing.id }, env: pushEnv });
    await failingOnce("SELECT account_id AS id FROM answers", async () => expect((await land()).status).toBe(500));
    expect(sent).toEqual([]);
    expect((await land()).status).toBe(201);
    expect(sent).toEqual([expect.stringContaining("Sam has cleared the room")]);
    // How it ended is news of its own, so it doesn't take the 🚨's place.
    expect(new Set(tries.map((one) => one.replaces)).size).toBe(2);
  });

  it("a catch-up takes the place of a try whose answer got lost, and is kept when it doesn't go either", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    await allowPushes(ari);
    answer = () => { throw new Error("no answer"); };
    await drop(sam, "stanky", "all", pushEnv);
    await allowPushes(ari);
    expect(sent).toEqual([]);
    answer = () => new Response(null, { status: 200 });
    await allowPushes(ari);
    expect(sent).toEqual([expect.stringContaining("Sam has cleared the room")]);
    expect(new Set(tries.map((one) => one.replaces)).size).toBe(1);
  });

  it("one catch-up Apple refuses is kept, and doesn't stop the next", async () => {
    const [ari, sam, kim] = [await account("Ari"), await account("Sam"), await account("Kim")];
    for (const pal of [sam, kim]) await palUp(ari, pal);
    await env.DB.prepare("DELETE FROM missed").run();
    await drop(sam, "stanky", "all", pushEnv);
    await new Promise((done) => setTimeout(done, 5));
    await drop(kim, "beer", "all", pushEnv);
    const waiting = () => env.DB.prepare("SELECT COUNT(*) AS n FROM missed WHERE account_id = ?1").bind(ari.id).first<number>("n");
    expect(await waiting()).toBe(2);
    answer = failing(1, () => new Response(JSON.stringify({ reason: "PayloadTooLarge" }), { status: 413 }));
    await allowPushes(ari);
    expect(sent).toEqual([expect.stringContaining("Kim")]);
    expect(await waiting()).toBe(1);
  });

  it("a poo sent late doesn't take the place of a newer one, and Apple holds it only while it's news", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    await drop(sam, "stanky", "all", pushEnv);
    const at = new Date(Date.now() - 20 * 3_600_000).toISOString();
    await post(sam, "/v1/drops", { type: "beer", to: "all", at });
    await allowPushes(ari);
    expect(sent).toContainEqual(expect.stringContaining("Sam has cleared the room"));
    tries = [];
    await post(sam, "/v1/drops", { type: "beer", to: "all", at });
    expect(tries[0].until).toBe(String(Math.floor(Date.parse(at) / 1000) + 2 * 86_400));
  });

  it.each(["the app opens", "the hourly clear-out"])("gives up two days after the poo, not after it was sent, and counts it once: %s", async (when) => {
    await env.DB.prepare("DELETE FROM event_counts").run();
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    const at = new Date(Date.now() - 20 * 3_600_000).toISOString();
    await post(sam, "/v1/drops", { type: "beer", to: "all", at });
    expect(await env.DB.prepare("SELECT created_at FROM missed WHERE account_id = ?1").bind(ari.id).first("created_at")).toBe(at);
    await env.DB.prepare("UPDATE missed SET created_at = '2026-01-01T00:00:00.000Z' WHERE account_id = ?1").bind(ari.id).run();
    if (when === "the app opens") await allowPushes(ari);
    await worker.scheduled({} as ScheduledController, env);
    expect(sent).toEqual([]);
    expect(await env.DB.prepare("SELECT SUM(count) AS n FROM event_counts WHERE name = 'missed_too_old'").first("n")).toBe(1);
  });
});

describe("while the database is down", () => {
  const FINDING_PHONES = "LEFT JOIN devices";
  const KEEPING_MISSED = "INSERT INTO missed";
  /** A database where every statement like one of these fails. */
  const down = (...like: string[]) => ({
    prepare: (text: string) => {
      if (like.some((one) => text.includes(one))) throw new Error("D1_ERROR: Network connection lost.");
      return env.DB.prepare(text);
    },
    batch: (all: D1PreparedStatement[]) => env.DB.batch(all),
  }) as unknown as D1Database;
  /** Does `work` while the database is down for longer than anybody waits after a request. */
  const whileDown = async (work: () => Promise<unknown>, ...like: string[]) => {
    const usual = pushEnv;
    pushEnv = { ...usual, DB: down(...(like.length > 0 ? like : [FINDING_PHONES])) };
    try {
      await work();
    } finally {
      pushEnv = usual;
    }
  };
  /** The next go at what's waiting about `who`. False when nothing is. */
  const aMinuteLater = async (who: TestAccount, db = env.DB) => {
    await runInDurableObject(env.UNSENT.getByName(who.id) as any, (it: any) => { it.env = { ...pushEnv, DB: db }; });
    return runDurableObjectAlarm(env.UNSENT.getByName(who.id));
  };
  const counts = async () => {
    const { results } = await env.DB.prepare("SELECT name, SUM(count) AS n FROM event_counts WHERE name LIKE 'told_%' OR name = 'missed_too_old' GROUP BY name").all<{ name: string; n: number }>();
    return Object.fromEntries(results.map((row) => [row.name, row.n]));
  };
  const pals = async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    await allowPushes(ari);
    return [ari, sam];
  };
  beforeEach(async () => void (await env.DB.prepare("DELETE FROM event_counts").run()));

  it.each(EVENTS)("Ari hears once it's back, and only once, when Sam $what", async ({ before, act, says }) => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    const ready = await before?.(ari, sam);
    await allowPushes(ari);
    await env.DB.prepare("DELETE FROM event_counts").run();
    await whileDown(() => act(ari, sam, ready));
    expect(await aMinuteLater(sam, down(FINDING_PHONES))).toBe(true);
    expect(sent).toEqual([]);
    expect(await aMinuteLater(sam)).toBe(true);
    expect(sent).toEqual([expect.stringContaining(says)]);
    expect(await aMinuteLater(sam)).toBe(false);
    await allowPushes(ari);
    expect(sent).toHaveLength(1);
    expect(await counts()).toEqual({ told_reached: 1 });
  });

  it("sends the oldest first, each with how long it's news", async () => {
    const [, sam] = await pals();
    const at = new Date(Date.now() - 20 * 3_600_000).toISOString();
    await whileDown(async () => {
      await drop(sam, "stanky", "all", pushEnv);
      await post(sam, "/v1/drops", { type: "beer", to: "all", at, words: "Older" });
    });
    await aMinuteLater(sam);
    expect(sent).toEqual([expect.stringContaining("Older"), expect.stringContaining("cleared the room")]);
    expect(tries[0].until).toBe(String(Math.floor(Date.parse(at) / 1000) + 2 * 86_400));
  });

  it("a go that's cut off after Apple took it sends the same one again, in its place", async () => {
    const [ari, sam] = await pals();
    await whileDown(() => drop(sam, "stanky", "all", pushEnv));
    const kept = await runInDurableObject(env.UNSENT.getByName(sam.id) as any, async (_it: any, state) => [...await state.storage.list()]);
    await aMinuteLater(sam);
    await runInDurableObject(env.UNSENT.getByName(sam.id) as any, async (_it: any, state) => {
      for (const [key, note] of kept) await state.storage.put(key, note);
      await state.storage.setAlarm(Date.now() + 60_000);
    });
    await aMinuteLater(sam);
    expect(tries).toHaveLength(2);
    expect(tries[1]).toEqual(tries[0]);
    expect(tries[0].replaces).toBeTruthy();
    await allowPushes(ari);
    expect(tries).toHaveLength(2);
  });

  it("whoever has no phone yet hears when they get one", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    await whileDown(() => drop(sam, "stanky", "all", pushEnv));
    await aMinuteLater(sam);
    expect(await counts()).toEqual({ told_no_phone: 1 });
    await allowPushes(ari);
    expect(sent).toEqual([expect.stringContaining("Sam has cleared the room")]);
  });

  it("what can't be kept as missed isn't lost, and nobody who heard hears again", async () => {
    const [ari, sam] = await pals();
    const kim = await account("Kim");
    await palUp(sam, kim);
    await whileDown(() => drop(sam, "stanky", "all", pushEnv), KEEPING_MISSED);
    expect(sent).toHaveLength(1);
    expect(await counts()).toEqual({ told_reached: 1 });
    await allowPushes(kim);
    expect(sent).toHaveLength(1);
    await aMinuteLater(sam);
    expect(tries.map((one) => one.phone)).toEqual([tries[0].phone, phones.toString(16).padStart(64, "0")]);
    expect(await counts()).toEqual({ told_reached: 2 });
    await allowPushes(ari);
    await allowPushes(kim);
    expect(sent).toHaveLength(2);
  });

  it("isn't told twice when it was kept as missed and only the answer got lost", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    const usual = pushEnv;
    const lost = { batch: (all: D1PreparedStatement[]) => env.DB.batch(all), prepare: (text: string) => {
      const real = env.DB.prepare(text);
      return text.includes(KEEPING_MISSED) ? { bind: (...all: unknown[]) => ({ run: async () => { await real.bind(...all).run(); throw new Error("D1_ERROR: Network connection lost."); } }) } : real;
    } } as unknown as D1Database;
    pushEnv = { ...usual, DB: lost };
    await drop(sam, "stanky", "all", pushEnv);
    pushEnv = usual;
    await env.DB.prepare("INSERT INTO devices (apns_token, account_id, environment, updated_at) VALUES (?1, ?2, 'production', ?3)").bind("f".repeat(64), ari.id, new Date().toISOString()).run();
    await aMinuteLater(sam);
    await allowPushes(ari);
    expect(sent).toHaveLength(1);
  });

  it.each<[string, (ari: TestAccount, sam: TestAccount) => Promise<unknown>]>([
    ["parted", (ari, sam) => call(`/v1/pals/${sam.id}`, { method: "DELETE", token: ari.token })],
    ["muted them", (ari, sam) => call(`/v1/pals/${sam.id}`, { method: "PATCH", token: ari.token, body: { muted: true } })],
  ])("says nothing once they've %s", async (_what, since) => {
    const [ari, sam] = await pals();
    await whileDown(() => drop(sam, "stanky", "all", pushEnv));
    await since(ari, sam);
    await aMinuteLater(sam);
    expect(sent).toEqual([]);
    expect(await aMinuteLater(sam)).toBe(false);
  });

  it("says nothing about details taken back, or an ask that's been answered", async () => {
    const [ari, sam] = await pals();
    const theirs = await drop(sam);
    await whileDown(() => setDetails(sam, theirs.id, { [ari.id]: LOCKED }));
    await setDetails(sam, theirs.id, {});
    await aMinuteLater(sam);

    const kim = await account("Kim");
    await whileDown(() => post(kim, "/v1/requests", { handle: ari.handle }));
    await post(ari, `/v1/requests/${kim.id}/accept`);
    await aMinuteLater(kim);
    expect(sent).toEqual([]);
  });

  it("gives up after two days, and counts it once the database can take the count", async () => {
    const [ari, sam] = await pals();
    await whileDown(() => drop(sam, "stanky", "all", pushEnv));
    await runInDurableObject(env.UNSENT.getByName(sam.id) as any, async (_it: any, state) => {
      for (const [key, note] of await state.storage.list<{ at: string }>()) await state.storage.put(key, { ...note, at: new Date(Date.now() - 2 * 86_400_000).toISOString() });
    });
    await aMinuteLater(sam, down("event_counts"));
    expect(await counts()).toEqual({});
    await aMinuteLater(sam);
    expect(await counts()).toEqual({ missed_too_old: 1 });
    expect(await aMinuteLater(sam)).toBe(false);
    await allowPushes(ari);
    expect(sent).toEqual([]);
  });
});

describe("how telling somebody went", () => {
  const told = async () => {
    const { results } = await env.DB.prepare("SELECT name, SUM(count) AS n FROM event_counts WHERE name LIKE 'told_%' GROUP BY name").all<{ name: string; n: number }>();
    return Object.fromEntries(results.map((row) => [row.name, row.n]));
  };
  const refuse = (status: number, reason: string) => () => new Response(JSON.stringify({ reason }), { status });
  beforeEach(async () => void (await env.DB.prepare("DELETE FROM event_counts").run()));

  it.each([
    ["told_reached", () => new Response(null, { status: 200 })],
    ["told_no_phone", refuse(410, "Unregistered")],
    ["told_refused", refuse(403, "InvalidProviderToken")],
    ["told_refused", refuse(400, "BadDeviceToken")],
    ["told_no_answer", refuse(503, "ServiceUnavailable")],
    ["told_no_answer", () => { throw new Error("no connection"); }],
  ])("is counted as %s", async (name, says) => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    await allowPushes(ari);
    answer = says as () => Response;
    await drop(sam, "beer", "all", pushEnv);
    expect(await told()).toEqual({ [name]: 1 });
  });

  it("counts every push Apple refused, even one that was only catching up", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    await drop(sam, "beer", "all", pushEnv);
    answer = refuse(400, "BadDeviceToken");
    await allowPushes(ari);
    const row = await env.DB.prepare("SELECT SUM(count) AS n FROM event_counts WHERE name = 'push_refused'").first<{ n: number }>();
    expect(row?.n).toBe(1);
  });

  it("counts people, not phones, and nobody who muted the sender", async () => {
    const [ari, sam, kim, lee] = [await account("Ari"), await account("Sam"), await account("Kim"), await account("Lee")];
    for (const pal of [ari, kim, lee]) await palUp(sam, pal);
    await allowPushes(ari);
    await allowPushes(ari);
    await call(`/v1/pals/${sam.id}`, { method: "PATCH", token: lee.token, body: { muted: true } });
    let first = true;
    answer = () => { const res = first ? refuse(410, "Unregistered")() : new Response(null, { status: 200 }); first = false; return res; };
    await drop(sam, "beer", "all", pushEnv);
    expect(await told()).toEqual({ told_reached: 1, told_no_phone: 1 });
  });
});
