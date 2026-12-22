import { afterEach, describe, expect, it, vi } from "vitest";
import { DROP_LINES } from "../src/push";
import { account, call, drop, env, makeP8, palUp } from "./helpers";

const TOKEN = "Fcm_Token:" + "aB".repeat(60);
const devices = async (id: string) =>
  (await env.DB.prepare("SELECT apns_token AS token, environment FROM devices WHERE account_id = ?1").bind(id).all()).results;

async function serviceAccount() {
  const pair = (await crypto.subtle.generateKey({ name: "RSASSA-PKCS1-v1_5", hash: "SHA-256", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]) }, true, ["sign", "verify"])) as CryptoKeyPair;
  const der = new Uint8Array((await crypto.subtle.exportKey("pkcs8", pair.privateKey)) as ArrayBuffer);
  const private_key = `-----BEGIN PRIVATE KEY-----\n${btoa(String.fromCharCode(...der))}\n-----END PRIVATE KEY-----\n`;
  // Access tokens are reused for each address, so every test has its own.
  const client_email = `push-${crypto.randomUUID()}@poopalz.iam`;
  return { json: JSON.stringify({ project_id: "poopalz", client_email, private_key }), client_email, publicKey: pair.publicKey };
}

function mockPush(fcm: (token: string) => Response | Promise<Response> = () => new Response("{}")) {
  const calls: { url: string; headers: Headers; body: string }[] = [];
  vi.spyOn(globalThis, "fetch").mockImplementation(async (input, init) => {
    calls.push({ url: String(input), headers: new Headers(init?.headers), body: String(init?.body) });
    if (String(input).includes("oauth2")) return Response.json({ access_token: "access", expires_in: 3600 });
    return String(input).includes("fcm.") ? fcm(JSON.parse(String(init?.body)).message.token) : new Response("{}");
  });
  return calls;
}

afterEach(() => vi.restoreAllMocks());

describe("pushes to Android", () => {
  it("a drop reaches an iPhone and an Android phone, each its own way, with one access token", async () => {
    const [a, b] = [await account("Ari"), await account("Bo")];
    await palUp(a, b);
    await call("/v1/devices", { token: b.token, body: { fcmToken: TOKEN } });
    await call("/v1/devices", { token: b.token, body: { apnsToken: "ab".repeat(32) } });
    const google = await serviceAccount();
    const e = { ...env, FCM_SERVICE_ACCOUNT: google.json, APNS_KEY_P8: (await makeP8()).pem, APNS_KEY_ID: "K" };
    const calls = mockPush();
    const { id } = await drop(a, "stanky", "all", e);
    await drop(a, "coffee", "all", e);

    const to = (host: string) => calls.filter((c) => c.url.includes(host));
    expect([to("oauth2").length, to("fcm.").length, to("push.apple.com").length]).toEqual([1, 2, 2]);
    const form = new URLSearchParams(to("oauth2")[0].body);
    expect(form.get("grant_type")).toBe("urn:ietf:params:oauth:grant-type:jwt-bearer");
    const [head, claims, signature] = form.get("assertion")!.split(".");
    const bytes = (part: string) => Uint8Array.from(atob(part.replace(/-/g, "+").replace(/_/g, "/")), (char) => char.charCodeAt(0));
    const read = (part: string) => JSON.parse(new TextDecoder().decode(bytes(part)));
    expect(read(head)).toEqual({ alg: "RS256", typ: "JWT" });
    expect(read(claims)).toMatchObject({
      iss: google.client_email, aud: "https://oauth2.googleapis.com/token", scope: "https://www.googleapis.com/auth/firebase.messaging",
    });
    expect(await crypto.subtle.verify("RSASSA-PKCS1-v1_5", google.publicKey, bytes(signature), new TextEncoder().encode(`${head}.${claims}`))).toBe(true);

    const [sent] = to("fcm.");
    expect(sent.url).toBe("https://fcm.googleapis.com/v1/projects/poopalz/messages:send");
    expect(sent.headers.get("authorization")).toBe("Bearer access");
    expect(JSON.parse(sent.body)).toEqual({
      message: {
        token: TOKEN,
        notification: { title: "Poopalz", body: DROP_LINES.stanky("Ari") },
        data: { kind: "drop", dropId: id, type: "stanky" },
        android: { priority: "high", notification: { channel_id: "drops" } },
      },
    });
  });

  it("forgets the phones FCM says are gone, whatever happens to the others", async () => {
    const [a, b] = [await account(), await account()];
    await palUp(a, b);
    const blames = (field: string) => Response.json({ error: { details: [{ fieldViolations: [{ field }] }] } }, { status: 400 });
    const answers: Record<string, () => Response | Promise<Response>> = {
      "offline-phone-000000000": () => { throw new TypeError("offline"); },
      "gone-phone-000000000000": () => new Promise((done) => setTimeout(() => done(new Response("{}", { status: 404 })), 50)),
      "malformed-phone-0000000": () => blames("message.token"),
      "wrong-message-000000000": () => blames("message.data"),
      "busy-phone-000000000000": () => new Response("{}", { status: 503 }),
    };
    for (const fcmToken of Object.keys(answers)) await call("/v1/devices", { token: b.token, body: { fcmToken } });
    mockPush((token) => answers[token]());
    await drop(a, "goodOl", "all", { ...env, FCM_SERVICE_ACCOUNT: (await serviceAccount()).json });
    expect((await devices(b.id)).map((d) => d.token).sort()).toEqual(["busy-phone-000000000000", "offline-phone-000000000", "wrong-message-000000000"]);
  });

  it("never logs a badly pasted key", async () => {
    const [a, b] = [await account(), await account()];
    await palUp(a, b);
    await call("/v1/devices", { token: b.token, body: { fcmToken: TOKEN } });
    const log = vi.spyOn(console, "error").mockImplementation(() => {});
    await drop(a, "goodOl", "all", { ...env, FCM_SERVICE_ACCOUNT: "MIIEvSECRET" });
    expect(JSON.stringify(log.mock.calls)).toContain("FCM_SERVICE_ACCOUNT");
    expect(JSON.stringify(log.mock.calls)).not.toContain("MIIE");
  });

  it("keeps a token's case, moves it to whoever registers it last, and forgets it", async () => {
    const [a, b] = [await account(), await account()];
    expect((await call("/v1/devices", { token: a.token, body: { fcmToken: "short" } })).body.error.code).toBe("invalid_push_token");
    await call("/v1/devices", { token: a.token, body: { fcmToken: TOKEN } });
    await call(`/v1/session?device=${encodeURIComponent(TOKEN)}`, { method: "DELETE", token: a.token });
    expect(await devices(a.id)).toEqual([]);
    for (const who of [a, b]) await call("/v1/devices", { token: who.token, body: { fcmToken: TOKEN } });
    expect([await devices(a.id), await devices(b.id)]).toEqual([[], [{ token: TOKEN, environment: "fcm" }]]);
    await call(`/v1/devices/${encodeURIComponent(TOKEN)}`, { method: "DELETE", token: b.token });
    expect(await devices(b.id)).toEqual([]);
  });
});
