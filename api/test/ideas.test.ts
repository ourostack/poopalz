import { afterEach, beforeAll, describe, expect, it, vi } from "vitest";
import worker from "../src/index";
import type { Env } from "../src/env";
import { pauses, resetJwtCache } from "../src/push";
import { account, call, env, makeP8 } from "./helpers";

const BOARD = "https://ideas.example.test/v1/boards/poopalz";
const withBoard = { ...env, IDEAS_BOARD: BOARD };
const code = async (token: string) => (await call("/v1/me", { token })).body.ideasCode as string;
const waiting = async () => (await env.DB.prepare("SELECT code FROM ideas_to_delete").all<{ code: string }>()).results.map((row) => row.code);

/** The idea board, and what it was asked to delete. */
function board(status = 200) {
  const asked: string[] = [];
  const it = { status, asked };
  vi.spyOn(globalThis, "fetch").mockImplementation(async (url, init) => {
    if (String(url) !== `${BOARD}/ideas` || init?.method !== "DELETE") throw new Error(`unexpected: ${String(url)}`);
    asked.push(new Headers(init.headers).get("authorization") ?? "");
    return Response.json({ ok: it.status < 300 }, { status: it.status });
  });
  return it;
}

describe("whose ideas are whose", () => {
  afterEach(() => void vi.restoreAllMocks());

  it("gives each account one code of its own, the same every time", async () => {
    const [ari, nina] = [await account("Ari"), await account("Nina")];
    const his = await code(ari.token);
    expect(his).toMatch(/^[0-9a-f]{64}$/);
    expect(await code(ari.token)).toBe(his);
    expect((await call("/v1/me", { method: "PATCH", token: ari.token, body: { name: "Ari M" } })).body.ideasCode).toBe(his);
    expect(await code(nina.token)).not.toBe(his);
    // From the first answer, so a new person has their board straight away.
    expect((ari as unknown as { ideasCode: string }).ideasCode).toBe(his);
  });

  it("takes the ideas down as the account goes, and once more after anything on its way has landed", async () => {
    const it = board();
    const ari = await account("Ari");
    const his = await code(ari.token);
    expect((await call("/v1/me", { method: "DELETE", token: ari.token, env: withBoard })).status).toBe(200);
    expect(it.asked).toEqual([`Bearer ${his}`]);
    expect(await waiting()).toContain(his);
    await env.DB.prepare("UPDATE ideas_to_delete SET at = '2026-01-01T00:00:00.000Z' WHERE code = ?1").bind(his).run();
    await worker.scheduled({} as ScheduledController, withBoard);
    expect(it.asked.filter((one) => one === `Bearer ${his}`)).toHaveLength(2);
    expect(await waiting()).not.toContain(his);
  });

  it("deletes the account when the board is down, and keeps asking until it answers", async () => {
    vi.spyOn(console, "error").mockImplementation(() => {});
    const it = board(503);
    const ari = await account("Ari");
    const his = await code(ari.token);
    expect((await call("/v1/me", { method: "DELETE", token: ari.token, env: withBoard })).body).toEqual({ ok: true, deleted: true });
    expect((await call("/v1/me", { token: ari.token })).status).toBe(401);
    await env.DB.prepare("UPDATE ideas_to_delete SET at = '2026-01-01T00:00:00.000Z' WHERE code = ?1").bind(his).run();
    await worker.scheduled({} as ScheduledController, withBoard);
    expect(await waiting()).toContain(his);
    it.status = 200;
    await worker.scheduled({} as ScheduledController, withBoard);
    expect(await waiting()).not.toContain(his);
  });
});

describe("news from the idea board", () => {
  let pushEnv: Env;
  beforeAll(async () => {
    pushEnv = { ...env, APNS_KEY_P8: (await makeP8()).pem, APNS_KEY_ID: "HR6Z29AZ4T", APNS_TEAM_ID: "743GT2AJ24" };
  });
  afterEach(() => {
    vi.restoreAllMocks();
    resetJwtCache();
  });

  const address = async (token: string) => (await call("/v1/me", { token })).body.ideasNews as string;
  const news = (body: object) => call("/v1/ideas/news", { method: "POST", body, env: pushEnv });
  const phone = (token: string, letter: string) => call("/v1/devices", { token, body: { apnsToken: letter.repeat(64), environment: "sandbox" } });

  function apns(status = 200) {
    const it = { status, sent: [] as Array<{ to: string; id: string | null; body: any }> };
    vi.spyOn(globalThis, "fetch").mockImplementation(async (url, init) => {
      it.sent.push({ to: String(url).split("/").pop()!, id: new Headers(init?.headers).get("apns-collapse-id"), body: JSON.parse(String(init?.body)) });
      return new Response(null, { status: it.status });
    });
    return it;
  }

  it("has an address for each account that isn't the code the board knows them by", async () => {
    const [ari, nina] = [await account("Ari"), await account("Nina")];
    const his = await address(ari.token);
    expect(his).toMatch(/^[0-9a-f]{64}$/);
    expect(await address(ari.token)).toBe(his);
    expect(his).not.toBe(await code(ari.token));
    expect(await address(nina.token)).not.toBe(his);
  });

  it("tells every phone of theirs and nobody else's, without saying whose idea it is", async () => {
    const [ari, nina] = [await account("Ari"), await account("Nina")];
    await phone(ari.token, "a");
    await phone(ari.token, "b");
    await phone(nina.token, "c");
    const it = apns();
    const to = await address(ari.token);
    for (const more of [{ kind: "answer", update: false }, { kind: "in", update: false }, { kind: "in", update: true }]) expect((await news({ to, ...more })).status).toBe(200);
    expect(it.sent.map((one) => one.to[0]).sort().join("")).toBe("aaabbb");
    expect(new Set(it.sent.map((one) => one.id))).toEqual(new Set(["ideas-answer", "ideas-in"]));
    expect(new Set(it.sent.map((one) => one.body.aps.alert.body)).size).toBe(3);
    for (const { body } of it.sent) {
      expect(body.kind).toBe("ideas");
      expect(body.aps.alert.body.toLowerCase()).not.toContain("your idea");
    }
  });

  it("gives the board an address while any phone of theirs wants to hear", async () => {
    const ari = await account("Ari");
    const goes = async () => (await call("/v1/ideas/news", { token: ari.token })).body.to;
    const pings = (on: unknown) => call("/v1/me", { method: "PATCH", token: ari.token, body: { ideasPings: on } });
    const to = await address(ari.token);
    expect(await goes()).toBeNull();
    await phone(ari.token, "a");
    expect(await goes()).toBe(to);
    const it = apns();
    expect((await pings(false)).body.ideasPings).toBe(false);
    expect(await goes()).toBeNull();
    // The board may not have heard yet, and mustn't think the account has gone.
    expect((await news({ to, kind: "in", update: false })).status).toBe(200);
    expect(it.sent).toEqual([]);
    // A new name, or a build from before the switch, leaves it off.
    expect((await call("/v1/me", { method: "PATCH", token: ari.token, body: { name: "Ari M" } })).body.ideasPings).toBe(false);
    expect((await pings("yes")).status).toBe(400);
    expect((await pings(true)).body.ideasPings).toBe(true);
    expect(await goes()).toBe(to);
    await news({ to, kind: "in", update: false });
    expect(it.sent).toHaveLength(1);
    expect((await call("/v1/ideas/news", {})).status).toBe(401);
  });

  it("answers the board so it asks again only when that could help", async () => {
    vi.spyOn(console, "error").mockImplementation(() => {});
    const ari = await account("Ari");
    const to = await address(ari.token);
    // No phone to tell: the line on Me is how he hears.
    expect((await news({ to, kind: "answer", update: false })).status).toBe(200);
    await phone(ari.token, "d");
    const ms = pauses.ms;
    pauses.ms = [];
    try {
      const it = apns(503);
      expect((await news({ to, kind: "answer", update: false })).status).toBe(503);
      // Something of ours is wrong, such as our key. The news waits until it's put right.
      it.status = 403;
      expect((await news({ to, kind: "answer", update: false })).status).toBe(503);
      it.status = 200;
      expect((await news({ to, kind: "answer", update: false })).status).toBe(200);
      let last = 200;
      for (let n = 0; n < 20 && last === 200; n++) last = (await news({ to, kind: "answer", update: false })).status;
      expect(last).toBe(429);
    } finally {
      pauses.ms = ms;
    }
    expect((await news({ to: "f".repeat(64), kind: "answer", update: false })).status).toBe(410);
    expect((await news({ to, kind: "party" })).status).toBe(400);
    await call("/v1/me", { method: "DELETE", token: ari.token });
    expect((await news({ to, kind: "answer", update: false })).status).toBe(410);
  });
});
