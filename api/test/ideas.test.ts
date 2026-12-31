import { afterEach, describe, expect, it, vi } from "vitest";
import worker from "../src/index";
import { account, call, env } from "./helpers";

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
