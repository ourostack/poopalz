import { afterEach, describe, expect, it, vi } from "vitest";
import { dropLine, resetJwtCache } from "../src/push";
import { account, call, drop, env, makeP8, palUp } from "./helpers";
import { bytes, receiver, text, unlock } from "./unlock";

const CHROME = "https://fcm.googleapis.com/fcm/send/abc:DEF_123";
const SAFARI = "https://web.push.apple.com/QGuQyavXutnMH";
const browser = await receiver();
const register = (who: { token: string }, endpoint: unknown, e = env, keys: unknown = browser.keys) =>
  call("/v1/devices", { token: who.token, env: e, body: { subscription: { endpoint, expirationTime: null, keys } } });
const devices = async (id: string) => (await env.DB.prepare("SELECT apns_token AS token, environment FROM devices WHERE account_id = ?1 ORDER BY token").bind(id).all()).results;

async function withWeb() {
  const pair = (await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"])) as CryptoKeyPair;
  return { e: { ...env, WEB_PUSH_KEY: JSON.stringify(await crypto.subtle.exportKey("jwk", pair.privateKey)) }, publicKey: pair.publicKey };
}

function mockPush(answer: (url: string) => Response | Promise<Response> = () => new Response(null, { status: 201 })) {
  const sent: { url: string; init: RequestInit; headers: Headers; body: Uint8Array }[] = [];
  vi.spyOn(globalThis, "fetch").mockImplementation(async (input, init) => {
    sent.push({ url: String(input), init: init as RequestInit, headers: new Headers(init?.headers), body: init?.body as unknown as Uint8Array });
    return answer(String(input));
  });
  return sent;
}

afterEach(() => {
  vi.restoreAllMocks();
  resetJwtCache();
});

describe("pushes to browsers", () => {
  it("a drop reaches each browser, signed for its push service, and only the browser can read it", async () => {
    const [a, b] = [await account("Ari"), await account("Bo")];
    await palUp(a, b);
    for (const endpoint of [CHROME, SAFARI]) await register(b, endpoint);
    const { e, publicKey } = await withWeb();
    const sent = mockPush();
    const { id } = await drop(a, "stanky", "all", e);

    expect(sent.map(({ url }) => url).sort()).toEqual([CHROME, SAFARI]);
    for (const { url, init, headers, body } of sent) {
      expect(JSON.parse(await unlock(browser, body))).toEqual({
        aps: { alert: { title: "Poopalz", body: dropLine("Ari", "stanky", 0) }, sound: "default", "thread-id": "drops", category: expect.anything() },
        kind: "drop", dropId: id, type: "stanky", tag: expect.any(String),
      });
      // What the push service can read.
      expect(Object.fromEntries(headers)).toEqual({
        authorization: expect.any(String), "content-encoding": "aes128gcm", "content-type": "application/octet-stream", ttl: expect.stringMatching(/^172(800|7\d\d)$/), urgency: "high",
      });
      expect(init.redirect).toBe("manual");

      const [, token, key] = headers.get("authorization")!.match(/^vapid t=(.+), k=(.+)$/)!;
      expect(key).toBe(text(new Uint8Array((await crypto.subtle.exportKey("raw", publicKey)) as ArrayBuffer)));
      const [head, claims, signature] = token.split(".");
      expect(await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, publicKey, bytes(signature), new TextEncoder().encode(`${head}.${claims}`))).toBe(true);
      const { aud, exp, sub } = JSON.parse(new TextDecoder().decode(bytes(claims)));
      expect([aud, sub]).toEqual([new URL(url).origin, "https://poopalz.com"]);
      expect(exp - Date.now() / 1000).toBeGreaterThan(3600);
      expect(exp - Date.now() / 1000).toBeLessThan(86_400);
    }
  });

  it("forgets browsers that are gone, tries busy ones again, and keeps the rest", async () => {
    vi.spyOn(console, "error").mockImplementation(() => {});
    const [a, b] = [await account(), await account()];
    await palUp(a, b);
    const at = (name: string) => `https://updates.push.services.mozilla.com/wpush/v2/${name}`;
    const statuses: Record<string, number> = { [at("busy")]: 503, [at("gone")]: 410, [at("lost")]: 404, [at("many")]: 429, [at("moved")]: 302, [at("refused")]: 403 };
    for (const endpoint of Object.keys(statuses)) await register(b, endpoint);
    const sent = mockPush((url) => new Response(null, { status: statuses[url] }));
    await drop(a, "goodOl", "all", (await withWeb()).e);
    expect((await devices(b.id)).map((d) => d.token)).toEqual([at("busy"), at("many"), at("moved"), at("refused")]);
    const tries = (name: string) => sent.filter(({ url }) => url === at(name));
    expect(["busy", "many", "gone", "lost", "moved", "refused"].map((name) => tries(name).length > 1)).toEqual([true, true, false, false, false, false]);
    // A later try takes the place of the one before.
    expect(new Set(await Promise.all(tries("busy").map(async ({ body }) => JSON.parse(await unlock(browser, body)).tag))).size).toBe(1);
  });

  it("keeps what a browser misses until there's a key, and iPhones still get theirs", async () => {
    const [a, b, c] = [await account(), await account(), await account()];
    await palUp(a, b);
    await palUp(a, c);
    await call("/v1/devices", { token: c.token, body: { apnsToken: "ab".repeat(32) } });
    await register(b, SAFARI);
    let sent = mockPush();
    await drop(a, "coffee", "all", { ...env, APNS_KEY_P8: (await makeP8()).pem, APNS_KEY_ID: "K" });
    expect(sent.map(({ url }) => new URL(url).hostname)).toEqual(["api.push.apple.com"]);
    vi.restoreAllMocks();
    sent = mockPush();
    await register(b, SAFARI, (await withWeb()).e);
    expect(await Promise.all(sent.map(async ({ url, body }) => [url, JSON.parse(await unlock(browser, body)).type]))).toEqual([[SAFARI, "coffee"]]);
  });

  it("never logs a badly pasted key", async () => {
    const [a, b] = [await account(), await account()];
    await palUp(a, b);
    await register(b, SAFARI);
    const log = vi.spyOn(console, "error").mockImplementation(() => {});
    const sent = mockPush();
    for (const WEB_PUSH_KEY of ["SECRET", JSON.stringify({ x: "SECRET", y: "SECRET", d: "SECRET" })]) await drop(a, "goodOl", "all", { ...env, WEB_PUSH_KEY });
    expect(sent).toEqual([]);
    expect(log).toHaveBeenCalledTimes(2);
    expect(log.mock.calls.flat().map(String).join()).not.toContain("SECRET");
  });

  it("sends only to push services we know, and never without keys", async () => {
    const a = await account();
    for (const endpoint of [undefined, 7, "nonsense", "http://web.push.apple.com/x", "https://example.com/x", "https://push.apple.com.example.com/x", "https://example.com/?.push.apple.com", "https://notfcm.googleapis.com/x", "https://web.push.apple.com:8443/x", "https://a:b@web.push.apple.com/x", `https://web.push.apple.com/${"x".repeat(2048)}`]) {
      expect((await register(a, endpoint)).body.error?.code, String(endpoint)).toBe("invalid_subscription");
    }
    expect((await call("/v1/devices", { token: a.token, body: { subscription: null } })).body.error.code).toBe("invalid_subscription");
    expect((await register(a, SAFARI, env, { p256dh: browser.keys.p256dh })).body.error.code).toBe("invalid_keys");
    expect(await devices(a.id)).toEqual([]);
  });

  it("keeps each browser once, and only somebody's newest ten", async () => {
    const a = await account();
    for (const part of ["#1", "#2", ""]) expect((await register(a, SAFARI + part)).body).toEqual({ device: { endpoint: SAFARI } });
    expect(await devices(a.id)).toHaveLength(1);
    await call("/v1/devices", { token: a.token, body: { apnsToken: "cd".repeat(32) } });
    for (let n = 10; n < 21; n++) await register(a, `${CHROME}${n}`);
    expect((await devices(a.id)).map((d) => d.token)).toEqual(["cd".repeat(32), ...Array.from({ length: 10 }, (_, n) => `${CHROME}${n + 11}`)]);
  });

  it("goes with whoever registers it last, with its new keys, and is forgotten", async () => {
    const [a, b] = [await account(), await account()];
    await palUp(a, b);
    await register(a, SAFARI);
    const newer = await receiver();
    expect((await register(b, SAFARI, env, newer.keys)).body).toEqual({ device: { endpoint: SAFARI } });
    expect([await devices(a.id), await devices(b.id)]).toEqual([[], [{ token: SAFARI, environment: "web" }]]);
    const sent = mockPush();
    await drop(a, "goodOl", "all", (await withWeb()).e);
    expect(JSON.parse(await unlock(newer, sent[0].body)).kind).toBe("drop");
    await call(`/v1/devices/${encodeURIComponent(SAFARI)}`, { method: "DELETE", token: b.token });
    expect(await devices(b.id)).toEqual([]);
  });
});
