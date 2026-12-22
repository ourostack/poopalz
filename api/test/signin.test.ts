import { afterEach, beforeAll, describe, expect, it, vi } from "vitest";
import { base64url, sha256Hex } from "../src/http";
import worker from "../src/index";
import { account, call, drop, env, makeP8, palUp, type TestAccount } from "./helpers";

const json64 = (value: object) => base64url(new TextEncoder().encode(JSON.stringify(value)));
const rsa = { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]) };
let pair: CryptoKeyPair;
let calls: string[] = [];

beforeAll(async () => {
  pair = (await crypto.subtle.generateKey(rsa, true, ["sign", "verify"])) as CryptoKeyPair;
});
afterEach(() => vi.restoreAllMocks());

interface AsWho { token?: string; email?: string; isPrivate?: boolean; env?: typeof env }

/** A token signed for `sub`, with the provider's servers faked. */
async function identityToken(sub: string, iss: string, aud: string, opts: AsWho): Promise<string> {
  const jwk = (await crypto.subtle.exportKey("jwk", pair.publicKey)) as JsonWebKey;
  calls = [];
  vi.spyOn(globalThis, "fetch").mockImplementation(async (input) => {
    calls.push(String(input));
    return Response.json({ keys: [{ ...jwk, kid: "k1" }], refresh_token: `refresh-${sub}` });
  });
  const now = Date.now() / 1000;
  const claims = {
    iss, aud, sub, exp: now + 600, iat: now, nonce: await sha256Hex("raw"),
    email: opts.email, email_verified: true, is_private_email: opts.isPrivate ?? false,
  };
  const unsigned = `${json64({ alg: "RS256", kid: "k1" })}.${json64(claims)}`;
  const signature = await crypto.subtle.sign(rsa.name, pair.privateKey, new TextEncoder().encode(unsigned));
  return `${unsigned}.${base64url(new Uint8Array(signature))}`;
}

async function apple(sub: string, opts: AsWho = {}) {
  const token = await identityToken(sub, "https://appleid.apple.com", "com.poopalz.app", opts);
  return call("/v1/signin", { token: opts.token, env: opts.env, body: { apple: { identityToken: token, nonce: "raw", code: "c1" } } });
}

async function google(sub: string, opts: AsWho = {}) {
  const idToken = await identityToken(sub, "https://accounts.google.com", "web-client", opts);
  return call("/v1/signin", { token: opts.token, env: opts.env ?? { ...env, GOOGLE_CLIENT_ID: "web-client" }, body: { google: { idToken, nonce: "raw" } } });
}

function mailbox() {
  const sent: { to: string; text: string }[] = [];
  const EMAIL = { send: async (mail: { to: string; text: string }) => void sent.push(mail) };
  return { sent, env: { ...env, EMAIL, EMAIL_FROM: "hello@poopalz.com" } };
}

async function emailLink(email: string, verifier = "phone-secret") {
  const box = mailbox();
  const res = await call("/v1/signin/email", { env: box.env, body: { email, challenge: await sha256Hex(verifier) } });
  expect(res.status).toBe(202);
  return /#([\w-]+)/.exec(box.sent[0].text)![1];
}
const openLink = (link: string, token?: string, verifier = "phone-secret") => call("/v1/signin", { token, body: { link, verifier } });
const signUp = (proof: string, handle?: string) => call("/v1/accounts", { body: { name: "Sam", handle, proof } });
const myPals = async (token: string) => (await call("/v1/pals", { token })).body.pals.map((p: TestAccount) => p.id).sort();

describe("signing in with Apple", () => {
  it("someone new makes an account, and a new phone finds it while the old one stays signed in", async () => {
    const first = await apple("new-1");
    expect(first.body).toEqual({ proof: expect.any(String) });
    const made = await signUp(first.body.proof, "newone");
    expect(made.status).toBe(201);

    const phone2 = await apple("new-1");
    expect(phone2.body.me).toMatchObject({ id: made.body.id, handle: "newone", signIns: ["apple"] });
    expect(phone2.body.token).not.toBe(made.body.token);
    for (const token of [made.body.token, phone2.body.token]) expect((await call("/v1/me", { token })).status).toBe(200);
  });

  it("a taken handle doesn't cost a new sign-in, and a proof makes one account", async () => {
    await call("/v1/accounts", { body: { name: "x", handle: "wanted" } });
    const { proof } = (await apple("new-2")).body;
    expect((await signUp(proof, "wanted")).status).toBe(409);
    expect((await signUp(proof, "second_choice")).status).toBe(201);
    expect((await signUp(proof, "third_choice")).body.error.code).toBe("proof_expired");
    expect((await signUp("made-up")).status).toBe(401);
  });

  it("an account from before sign-in keeps its token, handle and pals", async () => {
    const [a, b] = [await account("Ari"), await account("Bo")];
    await palUp(a, b);
    const res = await apple("legacy-1", { token: a.token });
    expect(res.body).toMatchObject({ token: a.token, me: { id: a.id, handle: a.handle, palCount: 1 } });
    expect(await myPals((await apple("legacy-1")).body.token)).toEqual([b.id]);
  });

  it("a second phone's account from before sign-in joins the first: pals, drops and count", async () => {
    const [one, two, bo, cy, dee] = [await account("One"), await account("Two"), await account("Bo"), await account("Cy"), await account("Dee")];
    await palUp(one, bo);
    await palUp(two, bo);
    await palUp(two, cy);
    await palUp(two, dee);
    await palUp(one, two);
    await drop(one);
    await drop(two);
    await drop(cy);
    await palUp(one, dee);
    await call("/v1/blocks", { token: one.token, body: { id: dee.id } });
    await apple("merge-1", { token: one.token });

    const res = await apple("merge-1", { token: two.token });
    expect(res.body.me).toMatchObject({ id: one.id, pooCount: 2, palCount: 2 });
    expect(await myPals(res.body.token)).toEqual([bo.id, cy.id].sort());
    expect(await myPals(cy.token)).toEqual([one.id]);
    expect(await myPals(dee.token)).toEqual([]);
    const { items } = (await call("/v1/feed", { token: res.body.token })).body;
    expect(items.map((i: { from: { id: string } }) => i.from.id).sort()).toEqual([one.id, one.id, cy.id].sort());
    expect((await call("/v1/me", { token: two.token })).status).toBe(401);
  });

  it("a token the last owner left on a phone never opens or joins their account", async () => {
    const [a, b] = [await account(), await account()];
    await apple("owner-1", { token: a.token });
    await apple("owner-2", { token: b.token });
    expect((await apple("owner-2", { token: a.token })).body.me.id).toBe(b.id);
    expect((await apple("stranger", { token: a.token })).body).toEqual({ proof: expect.any(String) });
    expect((await call("/v1/me", { token: a.token })).body).toMatchObject({ id: a.id, signIns: ["apple"] });
  });

  it("signing out ends that phone only", async () => {
    const a = await account();
    await apple("out-1", { token: a.token });
    const other = (await apple("out-1")).body.token;
    expect((await call("/v1/session", { method: "DELETE", token: a.token })).status).toBe(200);
    expect((await call("/v1/me", { token: a.token })).status).toBe(401);
    expect((await call("/v1/session", { method: "DELETE", token: other })).status).toBe(200);
    expect((await call("/v1/me", { token: other })).status).toBe(401);
    expect((await apple("out-1")).body.me.id).toBe(a.id);
  });

  it("signing out stops pushes to that phone", async () => {
    const a = await account();
    const devices = async () => (await env.DB.prepare("SELECT COUNT(*) AS n FROM devices WHERE account_id = ?1").bind(a.id).first<{ n: number }>())!.n;
    for (const device of ["ab", "cd"]) await call("/v1/devices", { token: a.token, body: { apnsToken: device.repeat(32) } });
    await call(`/v1/session?device=${"ab".repeat(32)}`, { method: "DELETE", token: a.token });
    expect(await devices()).toBe(1);
  });

  it("the hourly sweep deletes only what has expired", async () => {
    const { proof } = (await apple("sweep-1")).body;
    await env.DB.prepare("INSERT INTO proofs (token_hash, kind, subject, expires_at) VALUES ('old', 'email', 'old@example.com', '2020-01-01T00:00:00.000Z')").run();
    await worker.scheduled({} as ScheduledController, env);
    expect(await env.DB.prepare("SELECT 1 FROM proofs WHERE token_hash = 'old'").first()).toBeNull();
    expect((await signUp(proof)).status).toBe(201);
  });

  it("deleting the account frees the sign-in and tells Apple", async () => {
    const withKey = { ...env, APPLE_KEY_ID: "K", APPLE_KEY_P8: (await makeP8()).pem, APNS_TEAM_ID: "T" };
    const a = await account();
    await apple("gone-1", { token: a.token, env: withKey });
    calls = [];
    await call("/v1/me", { method: "DELETE", token: a.token, env: withKey });
    expect(calls).toEqual(["https://appleid.apple.com/auth/revoke"]);
    expect((await apple("gone-1")).body.proof).toBeTruthy();
  });
});

describe("signing in with Google", () => {
  it("makes an account, and finds the same one from an iPhone with the same address", async () => {
    const made = await signUp((await google("g-1", { email: "two.phones@gmail.com" })).body.proof);
    expect(made.body.signIns).toEqual(["google"]);
    expect((await google("g-1")).body.me.id).toBe(made.body.id);
    expect((await apple("g-apple", { email: "two.phones@gmail.com" })).body.me).toMatchObject({ id: made.body.id, signIns: ["apple", "email", "google"] });
  });

  it("says so when it isn't set up", async () => {
    expect((await google("g-2", { env })).body.error.code).toBe("google_unavailable");
  });
});

describe("signing in by email", () => {
  it("a link signs up, signs in on a new phone, and works once", async () => {
    const link = await emailLink("Sam@Example.com");
    const { proof } = (await openLink(link)).body;
    expect((await openLink(link)).body.error.code).toBe("proof_expired");
    const made = await signUp(proof);
    expect((await openLink(await emailLink("sam@example.com"))).body.me).toMatchObject({ id: made.body.id, signIns: ["email"] });
  });

  it("a link sent on by someone else does nothing, and the right phone can still use it", async () => {
    const [victim, link] = [await account(), await emailLink("attacker@example.com", "attacker-phone")];
    expect((await openLink(link, victim.token)).status).toBe(401);
    expect((await call("/v1/me", { token: victim.token })).body.signIns).toEqual([]);
    // Nor can the link skip that check by posing as the proof for a new account.
    expect((await signUp(link)).status).toBe(401);
    expect((await openLink(link, undefined, "attacker-phone")).status).toBe(200);
  });

  it("finds the account Apple made with the same address, and the other way round", async () => {
    const byApple = await signUp((await apple("both-1", { email: "both@example.com" })).body.proof);
    expect((await openLink(await emailLink("both@example.com"))).body.me).toMatchObject({ id: byApple.body.id, signIns: ["apple", "email"] });
    const byEmail = await signUp((await openLink(await emailLink("rev@example.com"))).body.proof);
    expect((await apple("both-2", { email: "rev@example.com" })).body.me).toMatchObject({ id: byEmail.body.id, signIns: ["apple", "email"] });
    // A hidden address is Apple's relay, so it never matches one.
    const hidden = await signUp((await apple("both-3", { email: "x@privaterelay.appleid.com", isPrivate: true })).body.proof);
    expect((await call("/v1/me", { token: hidden.body.token })).body.signIns).toEqual(["apple"]);
  });

  it("refuses a link past its time", async () => {
    const link = await emailLink("late@example.com");
    await env.DB.prepare("UPDATE proofs SET expires_at = '2020-01-01T00:00:00.000Z' WHERE token_hash = ?1").bind(await sha256Hex(link)).run();
    expect((await openLink(link)).status).toBe(401);
  });

  it("checks the address, limits mail to it, and says when mail is off", async () => {
    const box = mailbox();
    const challenge = await sha256Hex("s");
    const ask = (email: string, e = box.env as typeof env) => call("/v1/signin/email", { env: e, body: { email, challenge } });
    expect((await ask("nope")).body.error.code).toBe("invalid_email");
    expect((await call("/v1/signin/email", { env: box.env, body: { email: "a@example.com" } })).body.error.code).toBe("invalid_challenge");
    expect((await ask("off@example.com", { ...env, EMAIL: undefined })).status).toBe(503);
    for (let i = 0; i < 5; i++) expect((await ask("busy@example.com")).status).toBe(202);
    expect((await ask("busy@example.com")).status).toBe(429);
    expect(box.sent).toHaveLength(5);
  });
});

describe("telemetry", () => {
  it("counts an event per day and build, with nothing else in the row", async () => {
    const post = (body: object) => call("/v1/events", { body });
    for (let i = 0; i < 2; i++) expect((await post({ name: "drop_logged", build: "12" })).status).toBe(202);
    const { results } = await env.DB.prepare("SELECT * FROM event_counts").all();
    expect(results).toEqual([{ day: new Date().toISOString().slice(0, 10), build: "12", name: "drop_logged", count: 2 }]);
    expect((await post({ name: "bristol_4", build: "12" })).body.error.code).toBe("invalid_event");
    expect((await post({ name: "drop_logged", build: "12", type: "spicy" })).body.error.code).toBe("unexpected_field");
  });

  it("keeps a crash report once, for 90 days, and refuses an install ID", async () => {
    await env.DB.prepare("INSERT INTO diagnostics VALUES ('ancient', '2020-01-01T00:00:00.000Z', '{}')").run();
    const report = { kind: "crash", diagnosticId: "abcdef12-3456", signal: 11, frames: [{ binaryName: "Poopalz", offsetIntoBinaryTextSegment: 4 }] };
    for (let i = 0; i < 2; i++) expect((await call("/v1/diagnostics", { body: report })).status).toBe(202);
    const { results } = await env.DB.prepare("SELECT id FROM diagnostics").all();
    expect(results).toEqual([{ id: "abcdef12-3456" }]);
    expect((await call("/v1/diagnostics", { body: { ...report, installId: "abcdefgh" } })).status).toBe(400);
    expect((await call("/v1/diagnostics", { body: { kind: "crash" } })).body.error.code).toBe("invalid_report");
  });
});

it("a report emails whoever looks after reports, and a plain block doesn't", async () => {
  const [a, b, d] = [await account(), await account(), await account()];
  await palUp(a, b);
  await palUp(a, d);
  const box = mailbox();
  const e = { ...box.env, REPORTS_TO: "reports@example.com" };
  await call("/v1/blocks", { token: a.token, env: e, body: { id: d.id } });
  expect(box.sent).toHaveLength(0);
  await call("/v1/blocks", { token: a.token, env: e, body: { id: b.id, report: true } });
  expect(box.sent).toMatchObject([{ to: "reports@example.com" }]);
});
