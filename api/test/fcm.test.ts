import { afterEach, describe, expect, it, vi } from "vitest";
import { dropLine, resetJwtCache } from "../src/push";
import { account, call, drop, env, makeP8, palUp } from "./helpers";
import { bytes, receiver, unlock } from "./unlock";

const TOKEN = "Fcm_Token:" + "aB".repeat(60);
const IPHONE = "ab".repeat(32);
const devices = async (id: string) =>
  (await env.DB.prepare("SELECT apns_token AS token, environment FROM devices WHERE account_id = ?1 ORDER BY token").bind(id).all()).results;
const phone = await receiver();
/** What an Android phone registers. */
const droid = (fcmToken = TOKEN) => ({ fcmToken, keys: phone.keys });
const register = (who: { token: string }, body: object, e = env) => call("/v1/devices", { token: who.token, body, env: e });

async function serviceAccount() {
  const pair = (await crypto.subtle.generateKey({ name: "RSASSA-PKCS1-v1_5", hash: "SHA-256", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]) }, true, ["sign", "verify"])) as CryptoKeyPair;
  const der = new Uint8Array((await crypto.subtle.exportKey("pkcs8", pair.privateKey)) as ArrayBuffer);
  const private_key = `-----BEGIN PRIVATE KEY-----\n${btoa(String.fromCharCode(...der))}\n-----END PRIVATE KEY-----\n`;
  // Access tokens are reused for each service account, so every test has its own.
  const client_email = `push-${crypto.randomUUID()}@poopalz.iam`;
  return { json: JSON.stringify({ project_id: "poopalz", client_email, private_key }), client_email, publicKey: pair.publicKey };
}
const withFcm = async () => ({ ...env, FCM_SERVICE_ACCOUNT: (await serviceAccount()).json });
const withApns = async () => ({ ...env, APNS_KEY_P8: (await makeP8()).pem, APNS_KEY_ID: "K" });

/** Stands in for Google and Apple. `fcm` answers for one Android phone. */
function mockPush(fcm: (token: string) => Response | Promise<Response> = () => new Response("{}"), login = () => Response.json({ access_token: "access", expires_in: 3600 })) {
  const calls: { url: string; headers: Headers; body: string }[] = [];
  vi.spyOn(globalThis, "fetch").mockImplementation(async (input, init) => {
    calls.push({ url: String(input), headers: new Headers(init?.headers), body: String(init?.body) });
    if (String(input).includes("oauth2")) return login();
    return String(input).includes("fcm.") ? fcm(JSON.parse(String(init?.body)).message.token) : new Response("{}");
  });
  const to = (host: string) => calls.filter((c) => c.url.includes(host));
  const android = () => to("fcm.").map((c) => JSON.parse(c.body).message);
  /** What the phone reads once it has unlocked them. */
  const read = () => Promise.all(android().map(async (message) => JSON.parse(await unlock(phone, bytes(message.data.locked)))));
  return { to, android, read };
}

afterEach(() => {
  vi.restoreAllMocks();
  resetJwtCache();
});

describe("pushes to Android", () => {
  it("a drop reaches an iPhone and an Android phone, each its own way, with one access token", async () => {
    const [a, b] = [await account("Ari"), await account("Bo")];
    await palUp(a, b);
    await register(b, droid());
    await register(b, { apnsToken: IPHONE });
    const google = await serviceAccount();
    const e = { ...(await withApns()), FCM_SERVICE_ACCOUNT: google.json };
    const sent = mockPush();
    const { id } = await drop(a, "stanky", "all", e);
    await drop(a, "coffee", "all", e);

    expect([sent.to("oauth2").length, sent.to("fcm.").length, sent.to("push.apple.com").length]).toEqual([1, 2, 2]);
    const form = new URLSearchParams(sent.to("oauth2")[0].body);
    expect(form.get("grant_type")).toBe("urn:ietf:params:oauth:grant-type:jwt-bearer");
    const [head, claims, signature] = form.get("assertion")!.split(".");
    const read = (part: string) => JSON.parse(new TextDecoder().decode(bytes(part)));
    expect(read(head)).toEqual({ alg: "RS256", typ: "JWT" });
    expect(read(claims)).toMatchObject({ iss: google.client_email, aud: "https://oauth2.googleapis.com/token", scope: "https://www.googleapis.com/auth/firebase.messaging" });
    expect(await crypto.subtle.verify("RSASSA-PKCS1-v1_5", google.publicKey, bytes(signature), new TextEncoder().encode(`${head}.${claims}`))).toBe(true);

    const [first] = sent.to("fcm.");
    expect(first.url).toBe("https://fcm.googleapis.com/v1/projects/poopalz/messages:send");
    expect(first.headers.get("authorization")).toBe("Bearer access");
    // All that Google can read. The time is two days from when it happened, less the moment since.
    expect(sent.android()[0]).toEqual({ token: TOKEN, data: { locked: expect.any(String) }, android: { priority: "high", ttl: expect.stringMatching(/^172(800|7\d\d)s$/) } });
    expect((await sent.read())[0]).toEqual({
      aps: { alert: { title: "Poopalz", body: dropLine("Ari", "stanky", 0) }, sound: "default", "thread-id": "drops", category: expect.anything() },
      kind: "drop", dropId: id, type: "stanky", tag: expect.any(String),
    });
  });

  it("locks what a newer push takes the place of in with the rest", async () => {
    const [a, b] = [await account("Ari"), await account("Bo")];
    await register(a, droid());
    const e = await withFcm();
    const sent = mockPush();
    await call("/v1/pals", { token: b.token, env: e, body: { inviteCode: a.inviteCode } });
    const mine = await drop(a, "goodOl", "all");
    await call(`/v1/drops/${mine.id}/reactions`, { token: b.token, env: e, body: { emoji: "🙌" } });
    expect(await sent.read()).toMatchObject([
      { aps: { "thread-id": "pals" }, tag: `pal-${b.id}`, kind: "pal" },
      { aps: { "thread-id": "reactions" }, tag: expect.any(String), kind: "reaction", dropId: mine.id, emoji: "🙌" },
    ]);
    expect(JSON.stringify(sent.android())).not.toContain(b.id);
  });

  it("forgets the phones Google says are gone, whatever happens to the others", async () => {
    vi.spyOn(console, "error").mockImplementation(() => {});
    const [a, b] = [await account(), await account()];
    await palUp(a, b);
    const blames = (field: string) => Response.json({ error: { details: [{ fieldViolations: [{ field }] }] } }, { status: 400 });
    const refuses = (status: number, message: string, errorCode: string) => Response.json({ error: { message, details: [{ errorCode }] } }, { status });
    const answers: Record<string, () => Response | Promise<Response>> = {
      "offline-phone-000000000": () => { throw new TypeError("offline"); },
      "gone-phone-000000000000": () => refuses(404, "Requested entity was not found.", "UNREGISTERED"),
      "malformed-phone-0000000": () => blames("message.token"),
      "not-a-token-00000000000": () => refuses(400, "The registration token is not a valid FCM registration token", "INVALID_ARGUMENT"),
      "too-long-a-message-0000": () => refuses(400, "Android message is too big", "INVALID_ARGUMENT"),
      "wrong-address-000000000": () => new Response("<html>Not found</html>", { status: 404 }),
      "wrong-message-000000000": () => blames("message.data"),
      "busy-phone-000000000000": () => new Response("{}", { status: 503 }),
    };
    for (const fcmToken of Object.keys(answers)) await register(b, droid(fcmToken));
    mockPush((token) => answers[token]());
    await drop(a, "goodOl", "all", await withFcm());
    expect((await devices(b.id)).map((d) => d.token)).toEqual(["busy-phone-000000000000", "offline-phone-000000000", "too-long-a-message-0000", "wrong-address-000000000", "wrong-message-000000000"]);
  });

  it("keeps what an Android phone misses until Google can send it, and iPhones still get theirs", async () => {
    vi.spyOn(console, "error").mockImplementation(() => {});
    const [a, b, c] = [await account("Ari"), await account("Bo"), await account("Cal")];
    await palUp(a, b);
    await palUp(a, c);
    await register(c, { apnsToken: IPHONE });
    const apple = await withApns();
    // Google sign-in for the service account fails, then there's no key at all.
    let sent = mockPush(undefined, () => new Response("{}", { status: 401 }));
    await register(b, droid(), apple);
    await drop(a, "coffee", "all", { ...apple, FCM_SERVICE_ACCOUNT: (await serviceAccount()).json });
    expect([sent.to("fcm.").length, sent.to("push.apple.com").length]).toEqual([0, 1]);
    await register(b, droid(), apple);
    // The key is there, and Google won't take it.
    mockPush(undefined, () => new Response("{}", { status: 401 }));
    await register(b, droid(), await withFcm());
    sent = mockPush();
    await register(b, droid(), await withFcm());
    expect((await sent.read()).map((m) => m.type)).toEqual(["coffee"]);
  });

  it("tries again when Google doesn't answer, and the next try takes the last one's place", async () => {
    vi.spyOn(console, "error").mockImplementation(() => {});
    const [a, b, c] = [await account(), await account(), await account()];
    await palUp(a, b);
    await palUp(a, c);
    await register(b, droid());
    await register(c, { apnsToken: IPHONE });
    let tries = 0;
    const sent = mockPush(() => new Response("{}", { status: ++tries < 3 ? 503 : 200 }));
    await drop(a, "goodOl", "all", { ...(await withApns()), FCM_SERVICE_ACCOUNT: (await serviceAccount()).json });
    expect(new Set((await sent.read()).map((m) => m.tag)).size).toBe(1);
    // The iPhone had its already.
    expect([sent.android().length, sent.to("push.apple.com").length]).toEqual([3, 1]);
    expect((await env.DB.prepare("SELECT * FROM missed WHERE account_id = ?1").bind(b.id).all()).results).toEqual([]);
  });

  it.each<[string, number | null, () => Response, (() => Response)?]>([
    ["told_reached", null, () => new Response("{}")],
    ["told_no_phone", null, () => Response.json({ error: { details: [{ errorCode: "UNREGISTERED" }] } }, { status: 404 })],
    ["told_refused", 1, () => new Response("{}", { status: 403 })],
    ["told_no_answer", null, () => new Response("{}", { status: 503 })],
    ["told_no_answer", null, () => { throw new TypeError("offline"); }],
    ["told_refused", 1, () => new Response("{}"), () => new Response("{}", { status: 400 })],
    ["told_no_answer", null, () => new Response("{}"), () => new Response("{}", { status: 503 })],
    ["told_no_answer", null, () => new Response("{}"), () => { throw new TypeError("offline"); }],
  ])("counts how it went as %s", async (name, refused, phone, login) => {
    vi.spyOn(console, "error").mockImplementation(() => {});
    await env.DB.prepare("DELETE FROM event_counts").run();
    const [a, b] = [await account(), await account()];
    await palUp(a, b);
    await register(b, droid());
    mockPush(phone, login);
    await drop(a, "goodOl", "all", await withFcm());
    const { results } = await env.DB.prepare("SELECT name, count FROM event_counts WHERE name LIKE 'told_%' OR name = 'push_refused' ORDER BY name").all();
    expect(results).toEqual([...(refused ? [{ name: "push_refused", count: 1 }] : []), { name, count: 1 }]);
  });

  it("asks for a new access token once Google refuses the one it has", async () => {
    vi.spyOn(console, "error").mockImplementation(() => {});
    const [a, b] = [await account(), await account()];
    await palUp(a, b);
    await register(b, droid());
    const e = await withFcm();
    const sent = mockPush(() => new Response("{}", { status: 401 }));
    for (const type of ["goodOl", "coffee"]) await drop(a, type, "all", e);
    expect(sent.to("oauth2").length).toBe(2);
  });

  it("never logs a badly pasted key", async () => {
    const [a, b] = [await account(), await account()];
    await palUp(a, b);
    await register(b, droid());
    const log = vi.spyOn(console, "error").mockImplementation(() => {});
    for (const FCM_SERVICE_ACCOUNT of ["MIIEvSECRET", JSON.stringify({ project_id: "p", client_email: "x", private_key: "MIIEvSECRET*" })]) await drop(a, "goodOl", "all", { ...env, FCM_SERVICE_ACCOUNT });
    expect(log).toHaveBeenCalledTimes(2);
    expect(log.mock.calls.flat().map(String).join()).not.toContain("MIIE");
  });

  it("keeps a token's case, moves it to whoever registers it last, and forgets it", async () => {
    const [a, b] = [await account(), await account()];
    for (const fcmToken of ["short", 7, "spaces in it and long enough"]) expect((await register(a, { fcmToken })).body.error.code).toBe("invalid_fcm_token");
    for (const keys of [undefined, { ...phone.keys, auth: "short" }]) expect((await register(a, { fcmToken: TOKEN, keys })).body.error.code).toBe("invalid_keys");
    expect((await register(a, droid())).body).toEqual({ device: { fcmToken: TOKEN } });
    await call(`/v1/session?device=${encodeURIComponent(TOKEN)}`, { method: "DELETE", token: a.token });
    expect(await devices(a.id)).toEqual([]);
    const c = await account();
    for (const who of [b, c]) await register(who, droid());
    expect([await devices(b.id), await devices(c.id)]).toEqual([[], [{ token: TOKEN, environment: "fcm" }]]);
    await call(`/v1/devices/${encodeURIComponent(TOKEN)}`, { method: "DELETE", token: c.token });
    expect(await devices(c.id)).toEqual([]);
  });
});
