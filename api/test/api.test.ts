import { cleanWords } from "../src/handles";
import type { Env } from "../src/env";
import { describe, expect, it } from "vitest";
import { sha256Hex } from "../src/http";
import worker from "../src/index";
import { POO_TYPES, REACTION_EMOJI } from "../src/types";
import { account, call, drop, env, freshIp, newProof, palUp } from "./helpers";

describe("health and errors", () => {
  it("GET /health", async () => {
    const res = await call("/health");
    expect(res.status).toBe(200);
    expect(res.body).toEqual({ ok: true });
  });

  it("GET /health says which commit is live", async () => {
    const res = await call("/health", { env: { ...env, COMMIT: "abc123" } });
    expect(res.body).toEqual({ ok: true, commit: "abc123" });
  });

  it("unknown routes give a JSON 404", async () => {
    const res = await call("/v1/nope");
    expect(res.status).toBe(404);
    expect(res.body.error.code).toBe("not_found");
    expect(typeof res.body.error.message).toBe("string");
  });

  it("wrong method gives 405", async () => {
    const res = await call("/v1/accounts", { method: "GET" });
    expect(res.status).toBe(405);
    expect(res.body.error.code).toBe("method_not_allowed");
  });

  it("bad JSON gives 400", async () => {
    const res = await call("/v1/accounts", { method: "POST", rawBody: "{nope" });
    expect(res.status).toBe(400);
    expect(res.body.error.code).toBe("invalid_json");
  });
});

describe("accounts", () => {
  it("creates an account and stores only the token hash", async () => {
    const res = await call("/v1/accounts", { body: { name: "  Ari  Mendelow ", proof: await newProof() } });
    expect(res.status).toBe(201);
    const { id, token, name, handle, inviteCode } = res.body;
    expect(name).toBe("Ari Mendelow");
    expect(token).toMatch(/^[A-Za-z0-9_-]{43}$/); // 32 bytes base64url
    expect(handle).toMatch(/^arimendelow-[a-z0-9]{3}$/);
    expect(inviteCode).toMatch(/^[a-z0-9]{8}$/);
    const row = await env.DB.prepare("SELECT * FROM accounts WHERE id = ?1").bind(id).first<Record<string, unknown>>();
    expect(row).toBeTruthy();
    expect(Object.values(row!)).not.toContain(token);
    expect(row!.token_hash).toMatch(/^[0-9a-f]{64}$/);
  });

  it("refuses someone who hasn't signed in, says to update, and leaves nothing behind", async () => {
    const rows = async () => {
      const { results } = await env.DB.prepare("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE '_cf_%'").all<{ name: string }>();
      return Promise.all(results.map(async ({ name }) => [name, await env.DB.prepare(`SELECT COUNT(*) AS n FROM "${name}"`).first("n")]));
    };
    const before = await rows();
    for (const body of [{ name: "Ari" }, { name: "Ari", handle: "no_proof" }, { name: "Ari", proof: null }, { name: "" }]) {
      const res = await call("/v1/accounts", { body });
      expect(res.status).toBe(403);
      expect(res.body).toEqual({ error: { code: "update_app", message: expect.stringMatching(/^Update Poopalz/) } });
    }
    expect(await rows()).toEqual(before);
  });

  it("handles are unique and fall back for non-latin names", async () => {
    const a = await account("Sam");
    const b = await account("Sam");
    expect(a.handle).not.toBe(b.handle);
    const c = await account("💩💩");
    expect(c.handle).toMatch(/^pal-/);
  });

  it("rejects empty and too-long names", async () => {
    for (const name of ["", "   ", "x".repeat(25), 42]) {
      const res = await call("/v1/accounts", { body: { name, proof: await newProof() } });
      expect(res.status).toBe(400);
      expect(res.body.error.code).toBe("invalid_name");
    }
    expect((await call("/v1/accounts", { body: { name: "x".repeat(24), proof: await newProof() } })).status).toBe(201);
  });

  it("limits accounts and sign-in emails from one IP, and a refused name doesn't count", async () => {
    const ip = freshIp();
    expect((await call("/v1/accounts", { body: { name: "", proof: await newProof() }, ip })).status).toBe(400);
    for (let i = 0; i < 20; i++) {
      expect((await call("/v1/accounts", { body: { name: `bot${i}`, proof: await newProof() }, ip })).status).toBe(201);
    }
    const res = await call("/v1/accounts", { body: { name: "bot21", proof: await newProof() }, ip });
    expect(res.status).toBe(429);
    expect(res.body.error.code).toBe("rate_limited");
    expect(Number(res.headers.get("retry-after"))).toBeGreaterThan(0);
    expect((await call("/v1/accounts", { body: { name: "human", proof: await newProof() } })).status).toBe(201);

    const mail = { ...env, EMAIL: { send: async () => {} }, EMAIL_FROM: "hello@poopalz.com" } as unknown as typeof env;
    const ask = async (i: number, from: string) => (await call("/v1/signin/email", { env: mail, ip: from, body: { email: `bot${i}@example.com`, challenge: await sha256Hex("s") } })).status;
    for (let i = 0; i < 20; i++) expect(await ask(i, ip)).toBe(202);
    expect(await ask(20, ip)).toBe(429);
    expect(await ask(20, freshIp())).toBe(202);
  });
});

describe("handles", () => {
  const pick = async (handle: unknown, name = "Ari") => call("/v1/accounts", { body: { name, handle, proof: await newProof() } });

  it("you pick your own, in any case, with or without the @", async () => {
    const res = await pick("@Turd_Ferguson");
    expect(res.status).toBe(201);
    expect(res.body.handle).toBe("turd_ferguson");
  });

  it("a taken one is refused whatever the case, and the check offers a free one", async () => {
    await pick("bigdrop");
    const res = await pick("BigDrop");
    expect(res.status).toBe(409);
    expect(res.body.error).toEqual({ code: "handle_taken", message: "@bigdrop is taken." });
    const check = await call("/v1/handles/BIGDROP");
    expect(check.body).toEqual({ handle: "bigdrop", available: false, reason: "@bigdrop is taken.", suggestion: "bigdrop2" });
    expect((await call("/v1/handles/bigdrop2")).body).toEqual({ handle: "bigdrop2", available: true });
  });

  it("refuses bad shapes, reserved words and slurs", async () => {
    for (const handle of ["ab", "x".repeat(21), "-ari", "ari_", "a b c", "💩💩💩", "poopalz", "n4zi", 42]) {
      const res = await pick(handle);
      expect(res.status).toBe(400);
      expect(res.body.error.code).toBe("invalid_handle");
    }
    expect((await call("/v1/handles/ab")).body.available).toBe(false);
    for (const ok of ["shitlord", "ari", "x".repeat(20)]) expect((await pick(ok)).status).toBe(201);
  });

  it("changes later, frees the old one, and leaves everything alone when taken", async () => {
    const a = await account("Ari");
    const other = await account("Sam");
    const patch = (body: unknown) => call("/v1/me", { method: "PATCH", token: a.token, body });
    expect((await patch({ handle: "New-Ari" })).body.handle).toBe("new-ari");
    expect((await call(`/v1/handles/${a.handle}`)).body.available).toBe(true);
    const taken = await patch({ name: "Changed", handle: other.handle });
    expect(taken.status).toBe(409);
    expect((await call("/v1/me", { token: a.token })).body).toMatchObject({ name: "Ari", handle: "new-ari" });
  });
});

describe("invites and blocks", () => {
  it("an invite says who it's from", async () => {
    const a = await account("Ari");
    expect((await call(`/v1/invites/${a.inviteCode.toUpperCase()}`)).body).toEqual({ from: { name: "Ari", handle: a.handle } });
    expect((await call("/v1/invites/zzzzzzzz")).status).toBe(404);
  });

  it("a block ends the pair for good, hides drops, and keeps a report", async () => {
    const a = await account("Ari");
    const b = await account("Sam");
    await palUp(a, b);
    await drop(b);
    expect((await call("/v1/blocks", { token: a.token, body: { id: b.id, report: true } })).status).toBe(201);
    expect((await call("/v1/pals", { token: b.token })).body.pals).toEqual([]);
    expect((await call("/v1/feed", { token: a.token })).body.items).toEqual([]);
    for (const [me, them] of [[a, b], [b, a]]) {
      const res = await call("/v1/pals", { token: me.token, body: { inviteCode: them.inviteCode } });
      expect(res.body.error.code).toBe("invite_not_found");
    }
    const row = await env.DB.prepare("SELECT reported_at FROM blocks WHERE account_id = ?1").bind(a.id).first<{ reported_at: string }>();
    expect(row!.reported_at).toBeTruthy();
  });

  it("somebody we've had to rename can't pick another name or write, but still goes", async () => {
    const [a, b] = [await account("Ari"), await account("Sam")];
    await palUp(a, b);
    await env.DB.prepare("UPDATE accounts SET name = 'Pal', muzzled = 1 WHERE id = ?1").bind(b.id).run();
    for (const body of [{ name: "Worse" }, { handle: "worse_one" }]) {
      expect((await call("/v1/me", { method: "PATCH", token: b.token, body })).body.error.code).toBe("muzzled");
    }
    expect((await call("/v1/me", { method: "PATCH", token: b.token, body: { name: "Pal", findable: false } })).status).toBe(200);
    const sent = await call("/v1/drops", { token: b.token, body: { type: "pizza", to: "all", words: "Hello" } });
    expect([sent.status, sent.body.drop.words]).toEqual([201, undefined]);
  });

  it("only a pal can be blocked", async () => {
    const [a, b] = [await account(), await account()];
    expect((await call("/v1/blocks", { token: a.token, body: { id: b.id } })).status).toBe(400);
  });
});

describe("auth", () => {
  const authed: Array<[string, string, unknown?]> = [
    ["GET", "/v1/me"],
    ["PATCH", "/v1/me", { name: "x" }],
    ["DELETE", "/v1/me"],
    ["POST", "/v1/devices", { apnsToken: "ab".repeat(32), environment: "sandbox" }],
    ["DELETE", "/v1/devices/abcd"],
    ["POST", "/v1/pals", { inviteCode: "abc" }],
    ["GET", "/v1/pals"],
    ["DELETE", "/v1/pals/x"],
    ["POST", "/v1/blocks", { id: "x" }],
    ["POST", "/v1/drops", { type: "goodOl", to: "all" }],
    ["GET", "/v1/feed"],
    ["POST", "/v1/drops/x/reactions", { emoji: "🙌" }],
    ["DELETE", "/v1/drops/x/reactions"],
  ];
  for (const [method, path, body] of authed) {
    it(`${method} ${path} needs a valid token`, async () => {
      const none = await call(path, { method, body });
      expect(none.status).toBe(401);
      expect(none.body.error.code).toBe("unauthorized");
      const bogus = await call(path, { method, body, token: "A".repeat(43) });
      expect(bogus.status).toBe(401);
    });
  }
});

describe("me", () => {
  it("GET, PATCH and counts", async () => {
    const a = await account("Ari");
    const b = await account("Sam");
    await palUp(a, b);
    await drop(a);
    await drop(a, "coffee");
    const me = await call("/v1/me", { token: a.token });
    expect(me.status).toBe(200);
    expect(me.body).toEqual({ id: a.id, name: "Ari", handle: a.handle, inviteCode: a.inviteCode, pooCount: 2, palCount: 1, findable: false, byPhone: false, signIns: ["email"], ideasCode: expect.stringMatching(/^[0-9a-f]{64}$/), ideasNews: expect.stringMatching(/^[0-9a-f]{64}$/), ideasPings: true });

    const patched = await call("/v1/me", { method: "PATCH", token: a.token, body: { name: "Ari M" } });
    expect(patched.status).toBe(200);
    expect(patched.body.name).toBe("Ari M");
    expect(patched.body.handle).toBe(a.handle);
    expect((await call("/v1/me", { token: a.token })).body.name).toBe("Ari M");

    const bad = await call("/v1/me", { method: "PATCH", token: a.token, body: { name: "" } });
    expect(bad.status).toBe(400);
  });

  it("says whether an account still exists, without a sign-in", async () => {
    const a = await account("Ari");
    const exists = async (id: string) => (await call(`/v1/accounts/${id}`)).body;
    expect(await exists(a.id)).toEqual({ exists: true });
    await call("/v1/me", { method: "DELETE", token: a.token });
    expect(await exists(a.id)).toEqual({ exists: false });
  });

  it("DELETE /v1/me removes the account and every trace of it", async () => {
    const a = await account("Leaver");
    const b = await account("Stayer");
    await palUp(a, b);
    await call("/v1/devices", { token: a.token, body: { apnsToken: "cd".repeat(32), environment: "production" } });
    const mine = await drop(a, "stanky");
    const theirs = await drop(b, "pizza");
    await call(`/v1/drops/${theirs.id}/reactions`, { token: a.token, body: { emoji: "😂" } });
    await call(`/v1/drops/${mine.id}/reactions`, { token: b.token, body: { emoji: "🤢" } });

    const res = await call("/v1/me", { method: "DELETE", token: a.token });
    expect(res.status).toBe(200);
    expect(res.body.ok).toBe(true);

    expect((await call("/v1/me", { token: a.token })).status).toBe(401);
    const count = async (sql: string) => (await env.DB.prepare(sql).bind(a.id).first<{ n: number }>())!.n;
    expect(await count("SELECT COUNT(*) AS n FROM accounts WHERE id = ?1")).toBe(0);
    expect(await count("SELECT COUNT(*) AS n FROM devices WHERE account_id = ?1")).toBe(0);
    expect(await count("SELECT COUNT(*) AS n FROM pals WHERE account_id = ?1 OR pal_id = ?1")).toBe(0);
    expect(await count("SELECT COUNT(*) AS n FROM drops WHERE from_id = ?1")).toBe(0);
    expect(await count("SELECT COUNT(*) AS n FROM drop_recipients WHERE to_id = ?1")).toBe(0);
    expect(await count("SELECT COUNT(*) AS n FROM reactions WHERE from_id = ?1")).toBe(0);
    const orphan = await env.DB.prepare("SELECT COUNT(*) AS n FROM reactions WHERE drop_id = ?1").bind(mine.id).first<{ n: number }>();
    expect(orphan!.n).toBe(0);

    // B keeps their own drop, without A's reaction; A's drop is gone from B's feed.
    const feed = await call("/v1/feed", { token: b.token });
    expect(feed.body.items.map((i: any) => i.id)).toEqual([theirs.id]);
    expect(feed.body.items[0].reactions).toEqual([]);
    expect((await call("/v1/pals", { token: b.token })).body.pals).toEqual([]);
  });
});

describe("devices", () => {
  it("upserts, supports several per account, and deletes", async () => {
    const a = await account();
    const t1 = "AB".repeat(32);
    const t2 = "ef".repeat(32);
    const r1 = await call("/v1/devices", { token: a.token, body: { apnsToken: t1, environment: "sandbox" } });
    expect(r1.status).toBe(201);
    expect(r1.body.device).toEqual({ apnsToken: t1.toLowerCase(), environment: "sandbox" });
    await call("/v1/devices", { token: a.token, body: { apnsToken: t1, environment: "production" } });
    await call("/v1/devices", { token: a.token, body: { apnsToken: t2, environment: "sandbox" } });
    const rows = await env.DB.prepare("SELECT apns_token, environment FROM devices WHERE account_id = ?1 ORDER BY apns_token")
      .bind(a.id)
      .all();
    expect(rows.results).toEqual([
      { apns_token: t1.toLowerCase(), environment: "production" },
      { apns_token: t2, environment: "sandbox" },
    ]);
    const del = await call(`/v1/devices/${t1}`, { method: "DELETE", token: a.token });
    expect(del.status).toBe(200);
    const left = await env.DB.prepare("SELECT COUNT(*) AS n FROM devices WHERE account_id = ?1").bind(a.id).first<{ n: number }>();
    expect(left!.n).toBe(1);
  });

  it("moves a token to whoever registered it last", async () => {
    const a = await account();
    const b = await account();
    const t = "12".repeat(32);
    await call("/v1/devices", { token: a.token, body: { apnsToken: t, environment: "sandbox" } });
    await call("/v1/devices", { token: b.token, body: { apnsToken: t, environment: "sandbox" } });
    const row = await env.DB.prepare("SELECT account_id FROM devices WHERE apns_token = ?1").bind(t).first<{ account_id: string }>();
    expect(row!.account_id).toBe(b.id);
    // A cannot delete B's device.
    await call(`/v1/devices/${t}`, { method: "DELETE", token: a.token });
    expect(await env.DB.prepare("SELECT 1 FROM devices WHERE apns_token = ?1").bind(t).first()).toBeTruthy();
  });

  it("validates token and environment", async () => {
    const a = await account();
    expect((await call("/v1/devices", { token: a.token, body: { apnsToken: "nothex", environment: "sandbox" } })).body.error.code).toBe(
      "invalid_apns_token",
    );
    expect((await call("/v1/devices", { token: a.token, body: { apnsToken: "ab".repeat(32), environment: "prod" } })).body.error.code).toBe(
      "invalid_environment",
    );
  });
});

describe("pals", () => {
  it("are mutual immediately and idempotent", async () => {
    const a = await account("Ari");
    const b = await account("Sam");
    const res = await call("/v1/pals", { token: a.token, body: { inviteCode: b.inviteCode.toUpperCase() } });
    expect(res.status).toBe(201);
    expect(res.body.pal).toEqual({ id: b.id, name: "Sam", handle: b.handle, since: expect.any(String) });
    expect(res.body.created).toBe(true);

    const again = await call("/v1/pals", { token: a.token, body: { inviteCode: b.inviteCode } });
    expect(again.status).toBe(201);
    expect(again.body.created).toBe(false);
    const reverse = await call("/v1/pals", { token: b.token, body: { inviteCode: a.inviteCode } });
    expect(reverse.status).toBe(201);

    expect((await call("/v1/pals", { token: a.token })).body).toEqual({ pals: [{ id: b.id, name: "Sam", handle: b.handle, since: res.body.pal.since, muted: false, streak: 0, best: 0 }], requests: [], invites: [], asked: [], suggestions: [] });
    expect((await call("/v1/pals", { token: b.token })).body).toEqual({ pals: [{ id: a.id, name: "Ari", handle: a.handle, since: res.body.pal.since, muted: false, streak: 0, best: 0 }], requests: [], invites: [], asked: [], suggestions: [] });
  });

  it("can't add yourself or an unknown code", async () => {
    const a = await account();
    const self = await call("/v1/pals", { token: a.token, body: { inviteCode: a.inviteCode } });
    expect(self.status).toBe(400);
    expect(self.body.error.code).toBe("cannot_pal_self");
    const unknown = await call("/v1/pals", { token: a.token, body: { inviteCode: "zzzzzzzz" } });
    expect(unknown.status).toBe(404);
    expect(unknown.body.error.code).toBe("invite_not_found");
    expect((await call("/v1/pals", { token: a.token, body: {} })).status).toBe(400);
  });

  it("removing a pal removes both directions", async () => {
    const a = await account();
    const b = await account();
    await palUp(a, b);
    await drop(a);
    await drop(b);
    const res = await call(`/v1/pals/${a.id}`, { method: "DELETE", token: b.token });
    expect(res.status).toBe(200);
    expect((await call("/v1/pals", { token: a.token })).body.pals).toEqual([]);
    expect((await call("/v1/pals", { token: b.token })).body.pals).toEqual([]);
    expect((await call("/v1/me", { token: a.token })).body.palCount).toBe(0);
    for (const one of [a, b]) expect((await call("/v1/feed", { token: one.token })).body.items.map((i: { mine: boolean }) => i.mine)).toEqual([true]);
  });
});

describe("drops", () => {
  it("accepts every poo type and increments pooCount", async () => {
    const a = await account();
    for (const type of POO_TYPES) {
      const res = await call("/v1/drops", { token: a.token, body: { type, to: "all" }, anyKind: true });
      expect(res.status).toBe(201);
      expect(res.body.drop.type).toBe(type);
      expect(res.body.drop.id).toBeTruthy();
      expect(new Date(res.body.drop.at).toISOString()).toBe(res.body.drop.at);
    }
    expect((await call("/v1/me", { token: a.token })).body.pooCount).toBe(POO_TYPES.length);
  });

  it("sends a brick or a splash as a 💩 to a build that would lose its feed over one", async () => {
    const [a, b] = [await account("Eytan"), await account("Ari")];
    await palUp(a, b);
    for (const type of ["pizza", "brick", "splash"]) await call("/v1/drops", { token: a.token, body: { type, to: "all" }, anyKind: true });
    const types = async (anyKind: boolean) => (await call("/v1/feed", { token: b.token, anyKind })).body.items.map((item: any) => item.type).sort();
    expect(await types(true)).toEqual(["brick", "pizza", "splash"]);
    expect(await types(false)).toEqual(["goodOl", "goodOl", "pizza"]);
  });

  it("rejects unknown types and any health field", async () => {
    const a = await account();
    expect((await call("/v1/drops", { token: a.token, body: { type: "bristol4", to: "all" } })).body.error.code).toBe("invalid_type");
    for (const extra of ["bristol", "blood", "color", "pain", "note", "health"]) {
      const res = await call("/v1/drops", { token: a.token, body: { type: "perfect", to: "all", [extra]: 4 } });
      expect(res.status).toBe(400);
      expect(res.body.error.code).toBe("unexpected_field");
    }
    expect((await call("/v1/me", { token: a.token })).body.pooCount).toBe(0);
  });

  it("only drops on pals", async () => {
    const a = await account();
    const b = await account();
    const stranger = await account();
    await palUp(a, b);
    const bad = await call("/v1/drops", { token: a.token, body: { type: "gassy", to: [b.id, stranger.id] } });
    expect(bad.status).toBe(400);
    expect(bad.body.error.code).toBe("not_a_pal");
    expect((await call("/v1/drops", { token: a.token, body: { type: "gassy", to: [] } })).body.error.code).toBe("invalid_to");
    expect((await call("/v1/drops", { token: a.token, body: { type: "gassy" } })).body.error.code).toBe("invalid_to");
    expect((await call("/v1/drops", { token: a.token, body: { type: "gassy", to: [b.id] } })).status).toBe(201);
  });

  it("a clientId makes a retried drop count once", async () => {
    const a = await account();
    const b = await account();
    await palUp(a, b);
    const first = await call("/v1/drops", { token: a.token, body: { type: "perfect", to: "all", clientId: "outbox-0001" } });
    expect(first.status).toBe(201);
    const again = await call("/v1/drops", { token: a.token, body: { type: "perfect", to: "all", clientId: "outbox-0001" } });
    expect(again.status).toBe(200);
    expect(again.body.duplicate).toBe(true);
    expect(again.body.drop).toEqual(first.body.drop);
    expect((await call("/v1/me", { token: a.token })).body.pooCount).toBe(1);
    expect((await call("/v1/feed", { token: b.token })).body.items).toHaveLength(1);
    // Another account may use the same clientId.
    expect((await call("/v1/drops", { token: b.token, body: { type: "gassy", to: "all", clientId: "outbox-0001" } })).status).toBe(201);
    // A new clientId is a new drop.
    expect((await call("/v1/drops", { token: a.token, body: { type: "perfect", to: "all", clientId: "outbox-0002" } })).status).toBe(201);
  });

  it("validates clientId and keeps the client's time within a day", async () => {
    const a = await account();
    for (const clientId of ["short", 42, "has spaces in it", "x".repeat(65)]) {
      const res = await call("/v1/drops", { token: a.token, body: { type: "baby", to: "all", clientId } });
      expect(res.body.error.code).toBe("invalid_client_id");
    }
    const hourAgo = new Date(Date.now() - 60 * 60 * 1000).toISOString();
    const late = await call("/v1/drops", { token: a.token, body: { type: "baby", to: "all", clientId: "outbox-late", at: hourAgo } });
    expect(late.status).toBe(201);
    expect(late.body.drop.at).toBe(hourAgo);
    const ahead = await call("/v1/drops", { token: a.token, body: { type: "baby", to: "all", at: new Date(Date.now() + 3_600_000).toISOString() } });
    expect(Date.parse(ahead.body.drop.at)).toBeLessThanOrEqual(Date.now());
    const stale = await call("/v1/drops", { token: a.token, body: { type: "baby", to: "all", at: new Date(Date.now() - 25 * 3_600_000).toISOString() } });
    expect(stale.body.error.code).toBe("stale_drop");
    expect((await call("/v1/drops", { token: a.token, body: { type: "baby", to: "all", at: "yesterday" } })).body.error.code).toBe("invalid_at");
  });

  it("rate limits drops per account", async () => {
    const a = await account();
    for (let i = 0; i < 60; i++) await drop(a);
    const res = await call("/v1/drops", { token: a.token, body: { type: "giant", to: "all" } });
    expect(res.status).toBe(429);
    expect(res.body.error.code).toBe("rate_limited");
  });
});

describe("one from earlier, and changing when one was", () => {
  const ago = (days: number) => new Date(Date.now() - days * 86_400_000).toISOString();
  const add = (token: string, more: object = {}) => call("/v1/drops", { token, body: { type: "giant", to: "all", clientId: "earlier-0001", at: ago(5), earlier: true, ...more } });
  const move = (token: string, id: string, at: unknown) => call(`/v1/drops/${id}`, { method: "PATCH", token, body: { at } });
  const feed = async (token: string) => (await call("/v1/feed", { token })).body.items as { id: string; at: string; ourLine?: string; here: boolean; mine: boolean }[];

  it("goes in both feeds where it belongs, with no line, and once", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    const now = await drop(ari);
    const at = ago(5);
    const added = await add(ari.token, { at });
    expect(added).toMatchObject({ status: 201, body: { drop: { at, recipientCount: 1 } } });
    expect(await add(ari.token, { at })).toMatchObject({ status: 200, body: { duplicate: true } });
    for (const who of [ari, sam]) {
      const items = await feed(who.token);
      expect(items.map((item) => [item.id, item.here])).toEqual([[now.id, false], [added.body.drop.id, false]]);
      expect(items[1]).toMatchObject({ at });
      expect(items[1].ourLine).toBeUndefined();
    }
    expect((await call("/v1/me", { token: ari.token })).body.pooCount).toBe(2);
    // Theirs can be reacted to and deleted like any other.
    expect((await call(`/v1/drops/${added.body.drop.id}/reactions`, { token: sam.token, body: { emoji: "🔥" } })).status).toBe(201);
    expect((await call(`/v1/drops/${added.body.drop.id}`, { method: "DELETE", token: ari.token })).status).toBe(200);
    expect(await feed(sam.token)).toHaveLength(1);
  });

  it("shows both of two at the same time, however the pages fall", async () => {
    const ari = await account("Ari");
    const at = ago(5);
    const ids = [1, 2, 3].map(async (n) => (await add(ari.token, { at, clientId: `same-time-${n}` })).body.drop.id as string);
    const all = (await Promise.all(ids)).sort().reverse();
    const seen: string[] = [];
    let before: string | null = "";
    while (before !== null) {
      const page = (await call(`/v1/feed?limit=1${before && `&before=${encodeURIComponent(before)}`}`, { token: ari.token })).body as { items: { id: string }[]; nextBefore: string | null };
      seen.push(...page.items.map((item) => item.id));
      before = page.nextBefore;
    }
    expect(seen).toEqual(all);
  });

  it("lands a 🚨 whose time was changed as the same one", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    const brewing = await drop(ari, "warning");
    expect((await move(ari.token, brewing.id, ago(3))).status).toBe(200);
    expect((await call("/v1/drops", { token: ari.token, body: { type: "giant", to: "all", brewed: brewing.id } })).body.drop.id).toBe(brewing.id);
    expect((await feed(sam.token)).map((item) => item.id)).toEqual([brewing.id]);
  });

  it("needs a time, isn't in the future, and is nobody's answer, loo or 🚨", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    const theirs = await drop(sam);
    for (const bad of [{ at: undefined }, { earlier: false }, { earlier: "yes" }, { type: "warning" }, { loo: "pals" }, { with: theirs.id }, { too: theirs.id }, { brewed: theirs.id }]) {
      expect(await add(ari.token, bad), JSON.stringify(bad)).toMatchObject({ status: 400, body: { error: { code: "invalid_earlier" } } });
    }
    expect((await add(ari.token, { at: "last week" })).body.error.code).toBe("invalid_at");
    expect(Date.parse((await add(ari.token, { at: ago(-1) })).body.drop.at)).toBeLessThanOrEqual(Date.now());
  });

  it("changes the time for everybody, only on your own, and never to the future", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    const [one, two] = [await drop(ari), await drop(ari)];
    const at = ago(3);
    expect(await move(ari.token, two.id, at)).toEqual(expect.objectContaining({ status: 200, body: { ok: true, at } }));
    for (const who of [ari, sam]) expect((await feed(who.token)).map((item) => [item.id, item.at])).toEqual([[one.id, one.at], [two.id, at]]);
    expect((await move(sam.token, two.id, ago(1))).status).toBe(404);
    expect((await move(ari.token, "nothing", ago(1))).status).toBe(404);
    expect((await move(ari.token, two.id, "noon")).body.error.code).toBe("invalid_at");
    expect((await call(`/v1/drops/${two.id}`, { method: "PATCH", token: ari.token, body: { at, type: "baby" } })).body.error.code).toBe("unexpected_field");
    expect((await feed(sam.token))[1].at).toBe(at);
    expect(Date.parse((await move(ari.token, two.id, ago(-2))).body.at)).toBeLessThanOrEqual(Date.now());

    // The time it had goes after two days, and the date it counts for stays.
    const kept = () => env.DB.prepare("SELECT first_at, day FROM drops WHERE id = ?1").bind(two.id).first<{ first_at: string | null; day: string }>();
    const clear = () => worker.scheduled({} as ScheduledController, env);
    await clear();
    expect(await kept()).toEqual({ first_at: two.at, day: two.at.slice(0, 10) });
    const old = ago(2.1);
    await env.DB.prepare("UPDATE drops SET first_at = ?2 WHERE id = ?1").bind(two.id, old).run();
    // Moved to today, it's still too old to answer.
    await clear();
    expect((await kept())!.first_at).toBe(old);
    await move(ari.token, two.id, ago(4));
    await clear();
    expect(await kept()).toEqual({ first_at: null, day: two.at.slice(0, 10) });
  });
});

describe("deleting one", () => {
  const remove = (token: string, key: string) => call(`/v1/drops/${key}`, { method: "DELETE", token });
  const left = async (table: string, id: string, column = "drop_id") =>
    (await env.DB.prepare(`SELECT COUNT(*) AS n FROM ${table} WHERE ${column} = ?1`).bind(id).first<{ n: number }>())!.n;
  const pooCount = async (id: string) => (await env.DB.prepare("SELECT poo_count AS n FROM accounts WHERE id = ?1").bind(id).first<{ n: number }>())!.n;

  it("takes everything about it, for everybody, and only once", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    const [kept, gone] = [await drop(ari), await drop(ari)];
    expect((await call(`/v1/drops/${gone.id}/reactions`, { token: sam.token, body: { emoji: "🔥" } })).status).toBeLessThan(300);
    await env.DB.prepare("INSERT INTO pictures (id, from_id, drop_id, png, at) VALUES ('delete-me', ?1, ?2, ?3, ?4)").bind(sam.id, gone.id, new Uint8Array([1]), gone.at).run();
    await env.DB.prepare("UPDATE drop_recipients SET details = '{}' WHERE drop_id = ?1").bind(gone.id).run();
    expect(await left("answers", gone.id)).toBe(1);

    for (let i = 0; i < 2; i++) expect(await remove(ari.token, gone.id)).toMatchObject({ status: 200, body: { ok: true } });
    for (const table of ["drop_recipients", "reactions", "pictures", "answers", "here"]) expect(await left(table, gone.id), table).toBe(0);
    expect(await left("drops", gone.id, "id")).toBe(0);
    for (const who of [ari, sam]) expect((await call("/v1/feed", { token: who.token })).body.items.map((item: { id: string }) => item.id)).toEqual([kept.id]);
    expect(await pooCount(ari.id)).toBe(1);
  });

  it("leaves somebody else's alone, and needs a token", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    const theirs = await drop(ari);
    expect((await remove(sam.token, theirs.id)).status).toBe(200);
    expect((await call(`/v1/drops/${theirs.id}`, { method: "DELETE" })).status).toBe(401);
    expect(await left("drops", theirs.id, "id")).toBe(1);
    expect([await pooCount(ari.id), await pooCount(sam.id)]).toEqual([1, 0]);
  });

  it("goes by the key it was sent with too, and a late send of it is refused", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    const send = (who: typeof ari, clientId: string) => call("/v1/drops", { token: who.token, body: { type: "goodOl", to: "all", clientId } });
    const sent = await send(ari, "delete-0001");
    // One by its key, one by its id, and one that never got here.
    await remove(ari.token, "delete-0001");
    expect(await left("drops", sent.body.drop.id, "id")).toBe(0);
    await remove(ari.token, (await send(ari, "delete-0002")).body.drop.id);
    await remove(ari.token, "delete-0003");
    for (const key of ["delete-0001", "delete-0002", "delete-0003"]) expect(await send(ari, key)).toMatchObject({ status: 410, body: { error: { code: "drop_deleted" } } });
    expect(await pooCount(ari.id)).toBe(0);
    expect((await send(sam, "delete-0001")).status).toBe(201);
  });

  it("takes a 🚨 their phone never heard about, with what it turned out to be", async () => {
    const [ari, sam, kim] = [await account("Ari"), await account("Sam"), await account("Kim")];
    for (const pal of [sam, kim]) await palUp(ari, pal);
    const send = (type: string, to: unknown) => call("/v1/drops", { token: ari.token, body: { type, to, clientId: "delete-0004" } });
    const brewing = (await send("warning", "all")).body.drop.id;
    const landed = (await send("goodOl", [sam.id])).body.drop.id;
    expect(landed).not.toBe(brewing);
    await remove(ari.token, landed);
    for (const id of [brewing, landed]) expect(await left("drops", id, "id")).toBe(0);
    expect(await pooCount(ari.id)).toBe(0);
  });

  it("refuses what a 🚨 turned out to be, once the 🚨 is deleted", async () => {
    const [ari, sam, kim] = [await account("Ari"), await account("Sam"), await account("Kim")];
    for (const pal of [sam, kim]) await palUp(ari, pal);
    const send = (type: string, to: unknown, clientId: string, brewed?: string) => call("/v1/drops", { token: ari.token, body: { type, to, clientId, brewed } });
    // Deleted by its id, and by its key from a phone that never heard back.
    for (const by of ["id", "key"]) {
      const brewing = (await send("warning", "all", `brewing-${by}`)).body.drop.id;
      await remove(ari.token, by === "id" ? brewing : `brewing-${by}`);
      for (const to of ["all", [sam.id]]) expect(await send("goodOl", to, `landing-${by}`, brewing)).toMatchObject({ status: 410, body: { error: { code: "drop_deleted" } } });
    }
    expect(await left("drops", ari.id, "from_id")).toBe(0);
    expect(await pooCount(ari.id)).toBe(0);
  });

  it("stops one that's being sent at the same moment", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    // Deleted after the send has looked, and before it's kept.
    let deleted = false;
    const DB = new Proxy(env.DB, {
      get: (db, name) => name === "batch" ? async (statements: D1PreparedStatement[]) => {
        if (!deleted) {
          deleted = true;
          await remove(ari.token, "delete-0005");
        }
        return db.batch(statements);
      } : typeof (db as any)[name] === "function" ? (db as any)[name].bind(db) : (db as any)[name],
    });
    expect(await call("/v1/drops", { token: ari.token, env: { ...env, DB } as Env, body: { type: "goodOl", to: "all", clientId: "delete-0005" } })).toMatchObject({ status: 410 });
    expect(await left("drops", ari.id, "from_id")).toBe(0);
    expect(await pooCount(ari.id)).toBe(0);
  });
});

describe("feed", () => {
  it("shows my drops and drops sent to me, newest first", async () => {
    const a = await account("Ari");
    const b = await account("Sam");
    await palUp(a, b);
    const d1 = await drop(a, "coffee");
    // Two from the same millisecond have no newest.
    await new Promise((later) => setTimeout(later, 5));
    const d2 = await drop(b, "pizza", [a.id]);
    const res = await call("/v1/feed", { token: a.token });
    expect(res.status).toBe(200);
    expect(res.body.items.map((i: any) => i.id)).toEqual([d2.id, d1.id]);
    expect(res.body.items[0]).toEqual({
      id: d2.id,
      from: { id: b.id, name: "Sam", handle: b.handle },
      type: "pizza",
      at: d2.at,
      mine: false,
      here: false,
      ourLine: d2.ourLine,
      reactions: [],
    });
    expect(res.body.items[1].mine).toBe(true);
    // No health field anywhere in a feed item.
    expect(Object.keys(res.body.items[0]).sort()).toEqual(["at", "from", "here", "id", "mine", "ourLine", "reactions", "type"]);
  });

  it("a non-pal never sees a drop", async () => {
    const a = await account("Ari");
    const b = await account("Sam");
    const c = await account("Eve");
    await palUp(a, b);
    await palUp(b, c);
    const toB = await drop(a, "stanky", [b.id]);
    const toAll = await drop(a, "explosive", "all");
    // Eve is B's pal but not A's.
    expect((await call("/v1/feed", { token: c.token })).body.items).toEqual([]);
    // Eve can't react to it either.
    const peek = await call(`/v1/drops/${toB.id}/reactions`, { token: c.token, body: { emoji: "😂" } });
    expect(peek.status).toBe(404);
    // B sees both, in either order: they can be from the same millisecond.
    expect((await call("/v1/feed", { token: b.token })).body.items.map((i: any) => i.id).sort()).toEqual([toAll.id, toB.id].sort());
  });

  it("a pal added later does not see earlier drops", async () => {
    const a = await account();
    const b = await account();
    await drop(a, "beer");
    await palUp(a, b);
    expect((await call("/v1/feed", { token: b.token })).body.items).toEqual([]);
  });

  it("paginates with before and limit", async () => {
    const a = await account();
    const ids: string[] = [];
    for (let i = 0; i < 5; i++) {
      ids.unshift((await drop(a)).id);
      await new Promise((r) => setTimeout(r, 3));
    }
    const page1 = await call("/v1/feed?limit=2", { token: a.token });
    expect(page1.body.items.map((i: any) => i.id)).toEqual(ids.slice(0, 2));
    const page2 = await call(`/v1/feed?limit=2&before=${encodeURIComponent(page1.body.nextBefore)}`, { token: a.token });
    expect(page2.body.items.map((i: any) => i.id)).toEqual(ids.slice(2, 4));
    expect((await call("/v1/feed?before=garbage", { token: a.token })).status).toBe(400);
  });
});

describe("reactions", () => {
  it("one per person per drop, replaced on re-react, shown in the feed", async () => {
    const a = await account("Ari");
    const b = await account("Sam");
    await palUp(a, b);
    const d = await drop(a, "giant");
    const r1 = await call(`/v1/drops/${d.id}/reactions`, { token: b.token, body: { emoji: "🙌" } });
    expect(r1.status).toBe(201);
    expect(r1.body.reaction.emoji).toBe("🙌");
    const r2 = await call(`/v1/drops/${d.id}/reactions`, { token: b.token, body: { emoji: "🔥" } });
    expect(r2.status).toBe(201);
    const feed = await call("/v1/feed", { token: a.token });
    expect(feed.body.items[0].reactions).toHaveLength(1);
    expect(feed.body.items[0].reactions[0]).toMatchObject({ from: { id: b.id, name: "Sam" }, emoji: "🔥" });

    const un = await call(`/v1/drops/${d.id}/reactions`, { method: "DELETE", token: b.token });
    expect(un.status).toBe(200);
    expect((await call("/v1/feed", { token: a.token })).body.items[0].reactions).toEqual([]);
  });

  it("accepts the whole wheel, with or without variation selectors, and nothing else", async () => {
    const a = await account();
    const b = await account();
    await palUp(a, b);
    const d = await drop(a);
    for (const emoji of REACTION_EMOJI) {
      expect((await call(`/v1/drops/${d.id}/reactions`, { token: b.token, body: { emoji } })).status).toBe(201);
    }
    expect((await call(`/v1/drops/${d.id}/reactions`, { token: b.token, body: { emoji: "🙌\uFE0F" } })).body.reaction.emoji).toBe("🙌");
    // An animal, a heart, a flag, a country's, a keycap, a skin tone, a couple with two, and one from after this was written.
    for (const emoji of ["🦄", "❤️", "🇳🇿", "🏴\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}", "7️⃣", "👍🏽", "👩🏽‍❤️‍💋‍👨🏿", "\u{1FAE9}"]) {
      expect((await call(`/v1/drops/${d.id}/reactions`, { token: b.token, body: { emoji } })).body.reaction?.emoji, emoji).toBe(emoji);
    }
    for (const emoji of ["x", "", 1, "7", "🔥🔥", "🔥x", "🔥 ", "🔥\u0301", "🇳", "🇫🇺", "™", "🖕\u200D🍆\u200D💦", "🔥\u{E006B}\u{E0069}\u{E007F}", "\u200D", "👍🏽🏽", "🔥\u200D".repeat(5) + "🔥"]) {
      const res = await call(`/v1/drops/${d.id}/reactions`, { token: b.token, body: { emoji } });
      expect(res.status).toBe(400);
      expect(res.body.error.code).toBe("invalid_emoji");
    }
    expect((await call(`/v1/drops/nope/reactions`, { token: b.token, body: { emoji: "🙌" } })).status).toBe(404);
  });

  it("a recipient sees reactions from their own pals only", async () => {
    const a = await account("Ari");
    const b = await account("Sam");
    const c = await account("Cal");
    await palUp(a, b);
    await palUp(a, c); // B and C are not pals with each other
    const d = await drop(a, "spicy", "all");
    await call(`/v1/drops/${d.id}/reactions`, { token: c.token, body: { emoji: "🤢" } });
    await call(`/v1/drops/${d.id}/reactions`, { token: b.token, body: { emoji: "🔥" } });
    const bFeed = await call("/v1/feed", { token: b.token });
    expect(bFeed.body.items[0].reactions.map((r: any) => r.from.id)).toEqual([b.id]);
    const aFeed = await call("/v1/feed", { token: a.token });
    expect(aFeed.body.items[0].reactions).toHaveLength(2);
  });

  it("nobody reacts to their own: an older app hears yes, nothing is kept, and one from before is gone from every feed", async () => {
    const [a, b] = [await account("Ari"), await account("Sam")];
    await palUp(a, b);
    const [old, d] = [await drop(a, "spicy", "all"), await drop(a, "giant", "all")];
    await env.DB.prepare("INSERT INTO reactions (drop_id, from_id, emoji, at) VALUES (?1, ?2, '💪', ?3)").bind(old.id, a.id, new Date().toISOString()).run();
    for (const { id } of [old, d]) {
      await call(`/v1/drops/${id}/reactions`, { token: b.token, body: { emoji: "🔥" } });
      const res = await call(`/v1/drops/${id}/reactions`, { token: a.token, body: { emoji: "🙌" } });
      expect(res.status).toBe(201);
      expect(res.body.reaction).toMatchObject({ dropId: id, from: { id: a.id }, emoji: "🙌" });
    }
    expect(await env.DB.prepare("SELECT 1 FROM reactions WHERE drop_id = ?1 AND from_id = ?2").bind(d.id, a.id).first()).toBeNull();
    for (const who of [a, b]) {
      const { items } = (await call("/v1/feed", { token: who.token })).body;
      expect(items.map((item: any) => item.reactions.map((r: any) => r.from.id))).toEqual([[b.id], [b.id]]);
    }
  });
});

describe("own words", () => {
  const say = async (words: unknown) => {
    const [a, b] = [await account("Ari"), await account("Sam")];
    await palUp(a, b);
    const res = await call("/v1/drops", { token: a.token, body: { type: "spicy", to: "all", words, clientId: "outbox-words" } });
    expect(res.status).toBe(201);
    const [item] = (await call("/v1/feed", { token: b.token })).body.items;
    expect(item.words).toBe(res.body.drop.words);
    const again = await call("/v1/drops", { token: a.token, body: { type: "spicy", to: "all", words, clientId: "outbox-words" } });
    expect(again.body.drop.words).toBe(item.words);
    return item.words;
  };

  it("go to the pals who were told, on one line", async () => {
    expect(await say("  Oren just\navada\u202E cadabra'd his plumbing 🪄 ")).toBe("Oren just avada cadabra'd his plumbing 🪄");
    for (const fine of ["Torpedo away, a spicy one, suspicious, a retardant, snigger, Pakistan", "It was a go. Ok, no kikis", "Spic and span!", "A chink in the armour", "Our Maine coon watched", "Niggardly portions", "👨‍👩‍👧‍👦", "٩(◕‿◕)۶"]) expect(await say(fine)).toBe(fine);
    expect(await say("💩".repeat(100))).toBe("💩".repeat(100));
  });

  it("stay behind when they aren't fit to send, and the poo goes anyway", async () => {
    const bad = ["what a f4ggot", "n i g g e r", "n.i.g.g.e.r", "nig ger", "f a g got", "a k i k e", "neo-nazi", "you-kike", "kike,spic", "n!gger", "sp!c", "kike1", "nіgger", "ni\u200Bgger", "heil h1tler", "those spics", "kill your self"];
    for (const words of ["", "   ", "\u200B", "\u3164", 7, "x".repeat(101), ...bad]) expect([words, cleanWords(words)]).toEqual([words, null]);
    expect(await say(bad[0])).toBeUndefined();
  });
});
