import { afterEach, beforeAll, describe, expect, it, vi } from "vitest";
import type { Env } from "../src/env";
import { NEWS, buildCompanyPush, buildLatePush, buildDropPush, buildPalPush, buildReactionPush, dropLine, providerToken, resetJwtCache } from "../src/push";
import { POO_TYPES } from "../src/types";
import { account, call, drop, env, makeP8, palUp } from "./helpers";

let pushEnv: Env;
let publicKey: CryptoKey;

beforeAll(async () => {
  const key = await makeP8();
  publicKey = key.publicKey;
  pushEnv = { ...env, APNS_KEY_P8: key.pem, APNS_KEY_ID: "HR6Z29AZ4T", APNS_TEAM_ID: "743GT2AJ24" };
});

afterEach(() => {
  vi.restoreAllMocks();
  resetJwtCache();
});

function b64urlDecode(s: string): Uint8Array {
  const b64 = s.replace(/-/g, "+").replace(/_/g, "/") + "===".slice((s.length + 3) % 4);
  return Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
}

/** Captures APNs calls; answers with whatever `respond` returns. */
function mockApns(respond: (url: string) => Response = () => new Response(null, { status: 200 })) {
  const calls: Array<{ url: string; headers: Record<string, string>; body: any }> = [];
  vi.spyOn(globalThis, "fetch").mockImplementation(async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = String(input instanceof Request ? input.url : input);
    calls.push({
      url,
      headers: Object.fromEntries(new Headers(init?.headers).entries()),
      body: JSON.parse(String(init?.body)),
    });
    return respond(url);
  });
  return calls;
}

describe("push payloads", () => {
  it("every poo type has five silly lines of its own, each naming the dropper", () => {
    const lines = POO_TYPES.flatMap((t) => [0, 1, 2, 3, 4].map((n) => dropLine("Ari $&", t, n)));
    expect(new Set(lines).size).toBe(POO_TYPES.length * 5);
    for (const line of lines) expect(line).toContain("Ari $&");
    expect(dropLine("Ari", "stanky", 0)).toBe("Bada-Bing, Bada-Boom, Ari has cleared the room 😷💩");
    expect(dropLine("Ari", "stanky", 5)).toBe(dropLine("Ari", "stanky", 0));
  });

  it("puts somebody's own words under their name", () => {
    expect(buildDropPush("Ari", "coffee", "d1", { line: 1, words: "Mum says hi" }).payload.aps).toMatchObject({ alert: { title: "Ari ☕️", body: "Mum says hi" } });
  });

  it("drop push carries only the type", () => {
    const msg = buildDropPush("Ari", "coffee", "d1", { line: 2 });
    expect(msg.payload).toEqual({
      aps: { alert: { title: "Poopalz", body: dropLine("Ari", "coffee", 2) }, sound: "default", "thread-id": "drops", category: "drop" },
      kind: "drop",
      dropId: "d1",
      type: "coffee",
    });
  });

  it("says who, which emoji and what to do next in every line", () => {
    const bodies = (kind: keyof typeof NEWS, build: (line: number) => ReturnType<typeof buildPalPush>) => NEWS[kind].map((_, line) => (build(line).payload.aps as any).alert.body as string);
    const all = {
      reaction: bodies("reaction", (line) => buildReactionPush("{emoji} $&", "🦄", "d1", "reaction", line)),
      picture: bodies("picture", (line) => buildReactionPush("{emoji} $&", "👀", "d1", "picture", line)),
      pal: bodies("pal", (line) => buildPalPush({ id: "a1", name: "{emoji} $&" }, "pal", line)),
      ask: bodies("ask", (line) => buildPalPush({ id: "a1", name: "{emoji} $&" }, "ask", line)),
      company: bodies("company", (line) => buildCompanyPush(["{emoji} $&"], "d1", line)),
      late: NEWS.late.map((_, line) => (buildLatePush(["{emoji} $&"], "d1", line).payload.aps as any).alert.title as string),
    };
    for (const lines of Object.values(all)) {
      expect(new Set(lines).size).toBe(lines.length);
      for (const line of lines) expect(line).toContain("{emoji} $&");
    }
    for (const line of all.reaction) expect(line).toMatch(/🦄.*💩|💩.*🦄/u);
    for (const line of all.picture) expect(line).toContain("👀");
    for (const line of all.ask) expect(line).toContain("Say yes in My Pals");
    expect(all.reaction[0]).toBe("{emoji} $& 🦄 your 💩");
  });

  it("says who came in, and what it made your streak, in one go", () => {
    const body = (names: string[], streak = 0) => (buildCompanyPush(names, "d1", 0, streak).payload.aps as any).alert.body;
    expect(body(["Sam"])).toBe("🚪 Sam came to keep you company.");
    expect(body(["Sam", "Lee"], 7)).toBe("🚪 Sam and Lee came to keep you company.\n🔥 7-day streak with Sam! A whole week!");
    expect(body(["Sam", "Lee", "Cal"], 1)).toBe("🚪 Sam and 2 more came to keep you company.");
    expect(buildDropPush("Sam", "coffee", "d1", { line: 0, words: "Mum says hi" }, { too: true, streak: 8 }).payload.aps).toMatchObject({ alert: { title: "Sam is going too ☕️", body: "Mum says hi\n🔥 8-day streak with Sam!" } });
  });

  it("says who came late and where, and under it, whole, what a tap does", () => {
    const names = ["Jordan", "Maya"];
    for (const [line] of NEWS.late.entries()) {
      const { title, body } = (buildLatePush(names, "d1", line).payload.aps as any).alert;
      expect(title).toContain(names.join(" and "));
      expect(title).toContain("your loo");
      // Its title may be cut off after a long name, so this has to make sense without it.
      expect(body).toBe("You'd already flushed! Tap to see if they're still in there.");
      expect(body.length).toBeLessThanOrEqual(83);
    }
  });

  it("signs a valid ES256 provider token", async () => {
    const jwt = await providerToken(pushEnv, 1_800_000_000);
    const [h, c, s] = jwt.split(".");
    expect(JSON.parse(new TextDecoder().decode(b64urlDecode(h)))).toEqual({ alg: "ES256", kid: "HR6Z29AZ4T" });
    expect(JSON.parse(new TextDecoder().decode(b64urlDecode(c)))).toEqual({ iss: "743GT2AJ24", iat: 1_800_000_000 });
    const ok = await crypto.subtle.verify(
      { name: "ECDSA", hash: "SHA-256" },
      publicKey,
      b64urlDecode(s),
      new TextEncoder().encode(`${h}.${c}`),
    );
    expect(ok).toBe(true);
    // Reused within 40 minutes, refreshed after.
    expect(await providerToken(pushEnv, 1_800_000_000 + 60)).toBe(jwt);
    expect(await providerToken(pushEnv, 1_800_000_000 + 41 * 60)).not.toBe(jwt);
  });
});

describe("push delivery", () => {
  it("a drop pushes each recipient device to its own environment", async () => {
    const a = await account("Ari");
    const b = await account("Sam");
    const c = await account("Cal");
    await palUp(a, b);
    await palUp(a, c);
    const sandbox = "aa".repeat(32);
    const prod = "bb".repeat(32);
    await call("/v1/devices", { token: b.token, body: { apnsToken: sandbox, environment: "sandbox" } });
    await call("/v1/devices", { token: b.token, body: { apnsToken: prod, environment: "production" } });
    await call("/v1/devices", { token: a.token, body: { apnsToken: "cc".repeat(32), environment: "production" } });
    const calls = mockApns();
    const d = await drop(a, "stanky", [b.id], pushEnv);

    expect(calls.map((x) => x.url).sort()).toEqual([
      `https://api.push.apple.com/3/device/${prod}`,
      `https://api.sandbox.push.apple.com/3/device/${sandbox}`,
    ]);
    for (const x of calls) {
      expect(x.headers["apns-topic"]).toBe("com.poopalz.app");
      expect(x.headers["apns-push-type"]).toBe("alert");
      expect(x.headers.authorization).toMatch(/^bearer [\w-]+\.[\w-]+\.[\w-]+$/);
      expect(x.body).toEqual(buildDropPush("Ari", "stanky", d.id, { line: 0 }).payload);
    }
  });

  it("one added from earlier, and a changed time, ping nobody, now or when their phone turns up", async () => {
    const [a, b, c] = [await account("Ari"), await account("Sam"), await account("Cal")];
    for (const pal of [b, c]) await palUp(a, pal);
    await call("/v1/devices", { token: b.token, body: { apnsToken: "ab".repeat(32), environment: "production" } });
    const calls = mockApns();
    const at = new Date(Date.now() - 3 * 60_000).toISOString();
    const added = await call("/v1/drops", { token: a.token, env: pushEnv, body: { type: "giant", to: "all", at, earlier: true } });
    expect(added.status).toBe(201);
    expect((await call(`/v1/drops/${added.body.drop.id}`, { method: "PATCH", token: a.token, env: pushEnv, body: { at: new Date().toISOString() } })).status).toBe(200);
    await call("/v1/devices", { token: c.token, env: pushEnv, body: { apnsToken: "cd".repeat(32), environment: "production" } });
    expect(calls).toEqual([]);
    // The same one, sent the usual way, does.
    await drop(a, "giant", "all", pushEnv);
    expect(calls).toHaveLength(2);
  });

  it("a local Worker's pushes go to the relay it's given, and are otherwise the same", async () => {
    const a = await account("Ari");
    const b = await account("Sam");
    await palUp(a, b);
    await call("/v1/devices", { token: b.token, body: { apnsToken: "ee".repeat(32), environment: "sandbox" } });
    const calls = mockApns();
    const d = await drop(a, "goodOl", "all", { ...pushEnv, APNS_RELAY: "http://127.0.0.1:8790/apns" });
    expect(calls.map((x) => x.url)).toEqual([`http://127.0.0.1:8790/apns/3/device/${"ee".repeat(32)}`]);
    expect(calls[0].headers.authorization).toMatch(/^bearer /);
    expect(calls[0].body).toEqual(buildDropPush("Ari", "goodOl", d.id, { line: 0 }).payload);
  });

  it("says what the sender saw: their line, or their own words", async () => {
    const [a, b] = [await account("Ari"), await account("Sam")];
    await palUp(a, b);
    await call("/v1/devices", { token: b.token, body: { apnsToken: "ab".repeat(32), environment: "sandbox" } });
    const calls = mockApns();
    for (const says of [{ line: 3 }, { line: 3, words: "Mum says hi" }, { line: 3, words: "you kike" }]) await call("/v1/drops", { token: a.token, env: pushEnv, body: { type: "coffee", to: "all", ...says } });
    expect(calls.map((x) => x.body.aps.alert)).toEqual([
      { title: "Poopalz", body: dropLine("Ari", "coffee", 3) }, { title: "Ari ☕️", body: "Mum says hi" }, { title: "Poopalz", body: dropLine("Ari", "coffee", 3) },
    ]);
  });

  it("sends everybody the line its sender picked, whatever they had last time, and the feed says it too", async () => {
    const [a, b, c] = [await account("Nora"), await account("Felix"), await account("Lee")];
    await palUp(a, b);
    await palUp(a, c);
    for (const [who, token] of [[b, "b1"], [c, "c1"]] as const) await call("/v1/devices", { token: who.token, body: { apnsToken: token.repeat(32), environment: "sandbox" } });
    const calls = mockApns();
    const heard = (token: string) => calls.filter((x) => x.url.endsWith(token.repeat(32))).map((x) => x.body.aps.alert.body);
    const send = async (to: string[], body: object) => (await call("/v1/drops", { token: a.token, env: pushEnv, body: { type: "perfect", to, ...body } })).body.drop;
    const read = async (who: { token: string }) => (await call("/v1/feed", { token: who.token })).body.items.map((one: any) => one.ourLine).reverse();
    const picked = dropLine("Nora", "perfect", 4);
    expect((await send([b.id], { line: 4 })).ourLine).toBe(picked);
    await send([b.id, c.id], { line: 4, clientId: "outbox-line" });
    // A retry is answered with the line that went.
    expect((await send([b.id, c.id], { line: 2, clientId: "outbox-line" })).ourLine).toBe(picked);
    expect([heard("b1"), heard("c1")]).toEqual([[picked, picked], [picked]]);
    expect([await read(a), await read(b), await read(c)]).toEqual([[picked, picked], [picked, picked], [picked]]);

    // A build that picks none still sends everybody the same one.
    const { ourLine } = await send([b.id, c.id], {});
    expect(ourLine).toContain("Nora");
    expect([heard("b1").at(-1), heard("c1").at(-1), (await read(b)).at(-1)]).toEqual([ourLine, ourLine, ourLine]);
  });

  it("keeps the line that was sent, even once ours are reworded, and has none for words of their own or a poo from before", async () => {
    const [a, b] = [await account("Ari"), await account("Sam")];
    await palUp(a, b);
    const { id } = await drop(a, "coffee");
    const read = async () => (await call("/v1/feed", { token: b.token })).body.items[0];
    await env.DB.prepare("UPDATE drops SET our_line = 'What {name} really said' WHERE id = ?1").bind(id).run();
    expect((await read()).ourLine).toBe("What Ari really said");
    await env.DB.prepare("UPDATE drops SET our_line = NULL WHERE id = ?1").bind(id).run();
    expect(await read()).not.toHaveProperty("ourLine");
    const own = await call("/v1/drops", { token: a.token, body: { type: "coffee", to: "all", line: 1, words: "Mum says hi" } });
    expect(own.body.drop).not.toHaveProperty("ourLine");
    expect(await read()).toMatchObject({ words: "Mum says hi" });
    // Taken down after a report, they leave nothing in their place.
    await env.DB.prepare("UPDATE drops SET words = NULL WHERE from_id = ?1").bind(a.id).run();
    const after = await read();
    expect([after.words, after.ourLine]).toEqual([undefined, undefined]);
  });

  it("never gives somebody the same reaction line twice running", async () => {
    const [a, b] = [await account("Ari"), await account("Sam")];
    await palUp(a, b);
    await call("/v1/devices", { token: a.token, body: { apnsToken: "a1".repeat(32), environment: "sandbox" } });
    const calls = mockApns();
    const heard = (token: string) => calls.filter((x) => x.url.endsWith(token.repeat(32))).map((x) => x.body.aps.alert.body);
    const lines = NEWS.reaction.length;
    for (let n = 0; n <= lines; n++) {
      const one = await drop(a, "goodOl", "all");
      await call(`/v1/drops/${one.id}/reactions`, { token: b.token, body: { emoji: "🙌" }, env: pushEnv });
    }
    expect(new Set(heard("a1").slice(0, lines)).size).toBe(lines);
    expect(heard("a1")[lines]).toBe(heard("a1")[0]);
  });

  it("a reaction pushes the dropper, but not when an older app reacts to its own", async () => {
    const a = await account("Ari");
    const b = await account("Sam");
    await palUp(a, b);
    await call("/v1/devices", { token: a.token, body: { apnsToken: "dd".repeat(32), environment: "sandbox" } });
    const d = await drop(a, "goodOl", "all");
    const calls = mockApns();
    await call(`/v1/drops/${d.id}/reactions`, { token: b.token, body: { emoji: "🙌" }, env: pushEnv });
    expect(calls).toHaveLength(1);
    expect(calls[0].body.aps.alert.body).toBe("Sam 🙌 your 💩");
    await call(`/v1/drops/${d.id}/reactions`, { token: a.token, body: { emoji: "💪" }, env: pushEnv });
    expect(calls).toHaveLength(1);
  });

  it("a muted pal's drops and reactions don't push, and unmuting brings them back", async () => {
    const [a, b, c] = [await account("Ari"), await account("Sam"), await account("Lee")];
    await palUp(a, b);
    await palUp(a, c);
    await call("/v1/devices", { token: a.token, body: { apnsToken: "ab".repeat(32), environment: "sandbox" } });
    const mute = (muted: unknown, id = b.id) => call(`/v1/pals/${id}`, { method: "PATCH", token: a.token, body: { muted } });
    expect((await mute(true)).status).toBe(200);
    const calls = mockApns();
    const mine = await drop(a, "goodOl", "all");
    await drop(b, "beer", "all", pushEnv);
    await call(`/v1/drops/${mine.id}/reactions`, { token: b.token, body: { emoji: "🙌" }, env: pushEnv });
    expect(calls).toHaveLength(0);
    await drop(c, "beer", "all", pushEnv);
    expect(calls).toHaveLength(1);
    // The drop is still in the feed, only I can see the mute, and it's undone the same way.
    expect((await call("/v1/feed", { token: a.token })).body.items.map((i: any) => i.from.name)).toContain("Sam");
    expect((await call("/v1/pals", { token: a.token })).body.pals.map((p: any) => [p.name, p.muted])).toEqual([["Lee", false], ["Sam", true]]);
    expect((await call("/v1/pals", { token: b.token })).body.pals[0].muted).toBe(false);
    await mute(false);
    await drop(b, "beer", "all", pushEnv);
    expect(calls).toHaveLength(2);
    expect((await mute("yes")).status).toBe(400);
    expect((await mute(true, "nobody")).status).toBe(404);
  });

  it("an accepted invite pushes the inviter once", async () => {
    const a = await account("Ari");
    const b = await account("Sam");
    await call("/v1/devices", { token: a.token, body: { apnsToken: "fa".repeat(32), environment: "sandbox" } });
    const calls = mockApns();
    const accept = () => call("/v1/pals", { token: b.token, body: { inviteCode: a.inviteCode }, env: pushEnv });
    await accept();
    await accept();
    expect(calls).toHaveLength(1);
    expect(calls[0].body.kind).toBe("pal");
    expect(calls[0].body.aps.alert.body).toContain("Sam said yes");
  });

  it("skips push silently when the key is absent", async () => {
    const a = await account();
    const b = await account();
    await palUp(a, b);
    await call("/v1/devices", { token: b.token, body: { apnsToken: "ee".repeat(32), environment: "sandbox" } });
    const calls = mockApns();
    await drop(a, "beer", "all", { ...env, APNS_KEY_P8: undefined, APNS_KEY_ID: undefined });
    expect(calls).toHaveLength(0);
  });

  it("drops device tokens APNs reports as gone, keeps others", async () => {
    const a = await account();
    const b = await account();
    await palUp(a, b);
    const gone = "11".repeat(32);
    const bad = "22".repeat(32);
    const busy = "33".repeat(32);
    for (const t of [gone, bad, busy]) {
      await call("/v1/devices", { token: b.token, body: { apnsToken: t, environment: "production" } });
    }
    mockApns((url) => {
      if (url.endsWith(gone)) return Response.json({ reason: "Unregistered" }, { status: 410 });
      if (url.endsWith(bad)) return Response.json({ reason: "BadDeviceToken" }, { status: 400 });
      return Response.json({ reason: "TooManyRequests" }, { status: 429 });
    });
    const res = await call("/v1/drops", { token: a.token, body: { type: "watery", to: "all" }, env: pushEnv });
    expect(res.status).toBe(201);
    const { results } = await env.DB.prepare("SELECT apns_token FROM devices WHERE account_id = ?1").bind(b.id).all();
    expect(results).toEqual([{ apns_token: busy }]);
  });

  it("a push failure never fails the drop", async () => {
    const a = await account();
    const b = await account();
    await palUp(a, b);
    await call("/v1/devices", { token: b.token, body: { apnsToken: "44".repeat(32), environment: "sandbox" } });
    vi.spyOn(globalThis, "fetch").mockRejectedValue(new Error("network down"));
    const res = await call("/v1/drops", { token: a.token, body: { type: "warning", to: "all" }, env: pushEnv });
    expect(res.status).toBe(201);
  });
});
