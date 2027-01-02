import { afterEach, beforeAll, describe, expect, it, vi } from "vitest";
import { base64url, sha256Hex } from "../src/http";
import worker from "../src/index";
import { beforeSignIn as account, call, drop, env, makeP8, newProof, palUp, type TestAccount } from "./helpers";

const json64 = (value: object) => base64url(new TextEncoder().encode(JSON.stringify(value)));
const rsa = { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]) };
let pair: CryptoKeyPair;
let calls: string[] = [];

beforeAll(async () => {
  pair = (await crypto.subtle.generateKey(rsa, true, ["sign", "verify"])) as CryptoKeyPair;
});
afterEach(() => vi.restoreAllMocks());

/** Signs in with a token signed the way Apple's and Google's are, with their servers faked. */
async function signedIn(claims: object, body: (token: string) => object, opts: { token?: string; env?: typeof env; refresh?: string } = {}) {
  const jwk = (await crypto.subtle.exportKey("jwk", pair.publicKey)) as JsonWebKey;
  calls = [];
  vi.spyOn(globalThis, "fetch").mockImplementation(async (input) => {
    calls.push(String(input));
    return Response.json({ keys: [{ ...jwk, kid: "k1" }], refresh_token: opts.refresh });
  });
  const now = Date.now() / 1000;
  const unsigned = `${json64({ alg: "RS256", kid: "k1" })}.${json64({ exp: now + 600, iat: now, nonce: await sha256Hex("raw"), email_verified: true, ...claims })}`;
  const signature = await crypto.subtle.sign(rsa.name, pair.privateKey, new TextEncoder().encode(unsigned));
  return call("/v1/signin", { token: opts.token, env: opts.env, body: body(`${unsigned}.${base64url(new Uint8Array(signature))}`) });
}

/** Signs in with an Apple account named `sub`. */
const apple = (sub: string, opts: { token?: string; email?: string; isPrivate?: boolean; env?: typeof env } = {}) =>
  signedIn(
    { iss: "https://appleid.apple.com", aud: "com.poopalz.app", sub, email: opts.email, is_private_email: opts.isPrivate ?? false },
    (identityToken) => ({ apple: { identityToken, nonce: "raw", code: "c1" } }),
    { ...opts, refresh: `refresh-${sub}` },
  );

/** Signs in with a Google account named `sub`, as an Android phone does. */
const google = (sub: string, opts: { token?: string; email?: string } = {}) =>
  signedIn(
    { iss: "https://accounts.google.com", aud: "web.apps.googleusercontent.com", sub, email: opts.email },
    (idToken) => ({ google: { idToken, nonce: "raw" } }),
    { token: opts.token, env: { ...env, GOOGLE_CLIENT_ID: "web.apps.googleusercontent.com" } },
  );

function mailbox() {
  const sent: { to: string; subject: string; text: string }[] = [];
  const EMAIL = { send: async (mail: { to: string; subject: string; text: string }) => void sent.push(mail) };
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
    expect(first.body).toEqual({ proof: expect.any(String), foundBy: [] });
    const made = await signUp(first.body.proof, "newone");
    expect(made.status).toBe(201);

    const phone2 = await apple("new-1");
    expect(phone2.body.me).toMatchObject({ id: made.body.id, handle: "newone", signIns: ["apple"] });
    expect(phone2.body.token).not.toBe(made.body.token);
    for (const token of [made.body.token, phone2.body.token]) expect((await call("/v1/me", { token })).status).toBe(200);
  });

  it("a taken handle doesn't cost a new sign-in, and a proof makes one account", async () => {
    await call("/v1/accounts", { body: { name: "x", handle: "wanted", proof: await newProof() } });
    const { proof } = (await apple("new-2")).body;
    expect((await signUp(proof, "wanted")).status).toBe(409);
    expect((await signUp(proof, "second_choice")).status).toBe(201);
    expect((await signUp(proof, "third_choice")).body.error.code).toBe("proof_expired");
    expect((await signUp("made-up")).status).toBe(401);
  });

  it.each([
    ["the same handle", "overtaken", "overtaken"],
    ["another handle", "overtaken_2", "overtaken_3"],
  ])("a second try that overtakes the first says to sign in again, asking for %s", async (_, mine, handle) => {
    const sub = `signs-up-${mine}`;
    const { proof } = (await apple(sub)).body;
    // The first try finishes after the second has read the proof and before it writes.
    let first: ReturnType<typeof signUp> | undefined;
    let writing = false;
    const DB = {
      prepare: (sql: string) => {
        writing ||= sql.includes("INSERT INTO accounts");
        return env.DB.prepare(sql);
      },
      batch: async (rows: D1PreparedStatement[]) => {
        if (writing) await (first ??= signUp(proof, mine));
        return env.DB.batch(rows);
      },
    } as unknown as D1Database;
    const second = await call("/v1/accounts", { env: { ...env, DB }, body: { name: "Sam", handle, proof } });
    const made = await first!;
    expect(made.status).toBe(201);
    expect(second.status).toBe(401);
    expect(second.body.error).toMatchObject({ code: "proof_expired", message: "You already have an account. Sign in again to open it." });
    expect((await apple(sub)).body.me).toMatchObject({ id: made.body.id, handle: mine });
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
    const news = await drop(cy);
    await call(`/v1/drops/${news.id}/reactions`, { token: two.token, body: { emoji: "🔥" } });
    await palUp(one, dee);
    await call("/v1/blocks", { token: one.token, body: { id: dee.id } });
    await apple("merge-1", { token: one.token });

    const res = await apple("merge-1", { token: two.token });
    expect(res.body.me).toMatchObject({ id: one.id, pooCount: 2, palCount: 2 });
    expect(await myPals(res.body.token)).toEqual([bo.id, cy.id].sort());
    expect(await myPals(cy.token)).toEqual([one.id]);
    expect((await call("/v1/pals", { token: cy.token })).body.pals[0].streak).toBe(1);
    expect(await myPals(dee.token)).toEqual([]);
    const { items } = (await call("/v1/feed", { token: res.body.token })).body;
    expect(items.map((i: { from: { id: string } }) => i.from.id).sort()).toEqual([one.id, one.id, cy.id].sort());
  });

  it("a phone that never hears it joined an account still sends what's waiting, once, from that account", async () => {
    const [one, two, bo] = [await account("One"), await account("Two"), await account("Bo")];
    await palUp(two, bo);
    await apple("lost-1", { token: one.token });
    await apple("lost-1", { token: two.token });
    // The answer got lost, so the phone still has only its old token.
    const waiting = () => call("/v1/drops", { token: two.token, body: { type: "goodOl", to: "all", clientId: "waiting-1", at: new Date(Date.now() - 60_000).toISOString() } });
    const sent = await waiting();
    expect(sent.status).toBe(201);
    const again = await apple("lost-1", { token: two.token });
    expect(again.body.me).toMatchObject({ id: one.id, pooCount: 1 });
    expect((await call("/v1/drops", { token: again.body.token, body: { type: "goodOl", to: "all", clientId: "waiting-1" } })).body).toMatchObject({ duplicate: true, drop: { id: sent.body.drop.id } });
    const { items } = (await call("/v1/feed", { token: bo.token })).body;
    expect(items.map((i: { from: { id: string } }) => i.from.id)).toEqual([one.id]);
    await call("/v1/me", { method: "DELETE", token: again.body.token });
    expect((await call("/v1/me", { token: two.token })).status).toBe(401);
  });

  it("of two things missed that joining makes one, the newer stays", async () => {
    const [one, two, bo, cy] = [await account("One"), await account("Two"), await account("Bo"), await account("Cy")];
    const missed = (to: TestAccount, from: TestAccount, what: string, minute: number) =>
      env.DB.prepare("INSERT INTO missed (account_id, from_id, kind, payload, created_at) VALUES (?1, ?2, 'pal', ?3, ?4)")
        .bind(to.id, from.id, JSON.stringify({ what }), new Date(Date.now() - 3_600_000 + minute * 60_000).toISOString()).run();
    await missed(two, bo, "older", 1);
    await missed(one, bo, "newer", 2);
    await missed(one, cy, "older", 1);
    await missed(two, cy, "newer", 2);
    await missed(bo, two, "older", 1);
    await missed(bo, one, "newer", 2);
    await missed(cy, one, "older", 1);
    await missed(cy, two, "newer", 2);
    await apple("merge-2", { token: one.token });
    await apple("merge-2", { token: two.token });
    const { results } = await env.DB.prepare("SELECT account_id AS \"to\", from_id AS \"from\", json_extract(payload, '$.what') AS what FROM missed").all();
    const kept = [[one, bo], [one, cy], [bo, one], [cy, one]].map(([to, from]) => ({ to: to.id, from: from.id, what: "newer" }));
    expect(results).toHaveLength(4);
    expect(results).toEqual(expect.arrayContaining(kept));
  });

  it("a token the last owner left on a phone never opens or joins their account", async () => {
    const [a, b] = [await account(), await account()];
    await apple("owner-1", { token: a.token });
    await apple("owner-2", { token: b.token });
    expect((await apple("owner-2", { token: a.token })).body.me.id).toBe(b.id);
    expect((await apple("stranger", { token: a.token })).body).toEqual({ proof: expect.any(String), foundBy: [] });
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
    // A hidden address is Apple's relay, so it never matches one, whether or not Apple says it's private.
    for (const isPrivate of [true, false]) {
      const hidden = await signUp((await apple(`both-3-${isPrivate}`, { email: `${isPrivate}@privaterelay.appleid.com`, isPrivate })).body.proof);
      expect((await call("/v1/me", { token: hidden.body.token })).body.signIns).toEqual(["apple"]);
    }
  });

  it("someone who hid their email from Apple joins the pal who invited their real one by the invite's code", async () => {
    // Emailed invite, never opened its page, signed up with Hide My Email.
    const ari = await account("Ari");
    const { code } = (await call("/v1/invites", { token: ari.token, body: { toHash: await sha256Hex("lee@example.com") } })).body.invite;
    const lee = (await signUp((await apple("lee", { email: "e7@privaterelay.appleid.com", isPrivate: false })).body.proof)).body;
    const pals = async (token: string) => (await call("/v1/pals", { token })).body;
    expect(await pals(lee.token)).toMatchObject({ pals: [], requests: [] });
    expect((await call("/v1/pals", { token: lee.token, body: { inviteCode: code } })).status).toBe(201);
    expect((await pals(ari.token)).invites).toMatchObject([{ code, joinedId: lee.id }]);
    expect((await pals(lee.token)).pals).toMatchObject([{ id: ari.id }]);
  });

  it("forgets the hidden addresses kept before, and nobody loses their way in", async () => {
    const { default: sql } = await import("../migrations/0013_hidden_emails.sql?raw");
    const row = (kind: string, subject: string, id: string) =>
      env.DB.prepare("INSERT INTO identities (kind, subject, account_id, created_at) VALUES (?1, ?2, ?3, '2026-12-22')").bind(kind, subject, id);
    const [hidden, open, only] = [await account(), await account(), await account()];
    await env.DB.batch([
      row("apple", "a-1", hidden.id), row("email", "a1@privaterelay.appleid.com", hidden.id),
      row("apple", "a-2", open.id), row("email", "a2@example.com", open.id),
      row("email", "a3@privaterelay.appleid.com", only.id),
    ]);
    await env.DB.prepare(sql).run();
    const ways = async (who: TestAccount) => (await call("/v1/me", { token: who.token })).body.signIns;
    expect(await ways(hidden)).toEqual(["apple"]);
    expect(await ways(open)).toEqual(["apple", "email"]);
    expect(await ways(only)).toEqual(["email"]);
  });

  it("an account from before sign-in finds the invites sent to the email it signs in with", async () => {
    const [ari, kim, sam] = [await account("Ari"), await account("Kim"), await account("Sam")];
    for (const from of [ari, kim]) await call("/v1/invites", { token: from.token, body: { toHash: await sha256Hex("later@example.com") } });
    await palUp(kim, sam);
    expect((await openLink(await emailLink("later@example.com"), sam.token)).status).toBe(200);
    expect((await call("/v1/pals", { token: sam.token })).body.requests).toMatchObject([{ id: ari.id }]);
  });

  it("refuses a link past its time", async () => {
    const link = await emailLink("late@example.com");
    await env.DB.prepare("UPDATE proofs SET expires_at = '2020-01-01T00:00:00.000Z' WHERE token_hash = ?1").bind(await sha256Hex(link)).run();
    expect((await openLink(link)).status).toBe(401);
  });

  it("says when an address keeps bouncing, because trying it again won't help", async () => {
    const failing = (code: string) => ({ ...env, EMAIL: { send: async () => { throw Object.assign(new Error(code), { code }); } }, EMAIL_FROM: "hello@poopalz.com" });
    const ask = async (code: string) => call("/v1/signin/code", { env: failing(code), body: { to: "typo@example.com", challenge: await sha256Hex("s") } });
    expect(await ask("E_RECIPIENT_SUPPRESSED")).toMatchObject({ status: 400, body: { error: { code: "cannot_email" } } });
    expect(await ask("E_DELIVERY_FAILED")).toMatchObject({ status: 502, body: { error: { code: "email_failed" } } });
  });

  it("checks the address, limits mail to it, and says when mail is off", async () => {
    const box = mailbox();
    const challenge = await sha256Hex("s");
    const ask = (email: string, e = box.env as typeof env) => call("/v1/signin/email", { env: e, ip: "203.0.113.9", body: { email, challenge } });
    expect((await ask("nope")).body.error.code).toBe("invalid_email");
    expect((await call("/v1/signin/email", { env: box.env, body: { email: "a@example.com" } })).body.error.code).toBe("invalid_challenge");
    expect((await ask("off@example.com", { ...env, EMAIL: undefined })).status).toBe(503);
    for (let i = 0; i < 5; i++) expect((await ask("busy@example.com")).status).toBe(202);
    expect((await ask("busy@example.com")).status).toBe(429);
    expect(box.sent).toHaveLength(5);
    // Somebody else asking doesn't use up yours.
    expect((await call("/v1/signin/email", { env: box.env, body: { email: "busy@example.com", challenge } })).status).toBe(202);
  });
});

describe("signing in with a code", () => {
  const phone = "(555) 201-0123";
  const twilioEnv = { ...env, TWILIO_KEY_SID: "SK1", TWILIO_KEY_SECRET: "s", TWILIO_VERIFY_SERVICE: "VA1", TWILIO_VERIFY_TEMPLATE: "HJ1" };
  let texts: Record<string, string>[] = [];
  const twilio = (status = 201, code?: number) => {
    texts = [];
    vi.spyOn(globalThis, "fetch").mockImplementation(async (_url, init) => {
      const sent = Object.fromEntries(new URLSearchParams(init!.body as string));
      if (sent.Status !== "canceled") texts.push(sent);
      return Response.json({ code }, { status });
    });
  };
  const ask = async (to: string, opts: { env?: typeof env; verifier?: string } = {}) =>
    call("/v1/signin/code", { env: opts.env ?? twilioEnv, body: { to, challenge: await sha256Hex(opts.verifier ?? "phone-secret") } });
  const enter = (code: string, verifier = "phone-secret") => call("/v1/signin", { env: twilioEnv, body: { code, verifier } });
  const wrong = (code: string) => String((Number(code) + 1) % 1_000_000).padStart(6, "0");

  it("a texted code signs up, signs in on a new phone however the number is typed, and works once", async () => {
    twilio();
    expect((await ask(phone)).status).toBe(202);
    expect(texts).toEqual([{ To: "+15552010123", Channel: "sms", CustomCode: expect.stringMatching(/^\d{6}$/), TemplateSid: "HJ1" }]);
    const code = texts[0].CustomCode;
    const { proof } = (await enter(code)).body;
    expect(texts[1]).toEqual({ Status: "approved" });
    expect((await enter(code)).body.error.code).toBe("wrong_code");
    const made = await signUp(proof);
    expect(made.body.signIns).toEqual(["phone"]);
    await ask("+1 555 201 0123");
    expect((await enter(texts[2].CustomCode)).body.me).toMatchObject({ id: made.body.id, signIns: ["phone"] });
  });

  it("an email carries a code and a link, and using one spends the other", async () => {
    const box = mailbox();
    const read = () => {
      const { text, subject } = box.sent.at(-1)!;
      return { code: /^(\d{6}) is your Poopalz code$/.exec(subject)![1], link: /https:\/\/poopalz\.com\/signin#([\w-]+)/.exec(text)![1] };
    };
    expect((await ask("Code@Example.com", { env: box.env as typeof env })).status).toBe(202);
    const one = read();
    expect((await enter(one.code)).body).toEqual({ proof: expect.any(String), foundBy: ["email"] });
    expect((await openLink(one.link)).status).toBe(401);
    await ask("code@example.com", { env: box.env as typeof env });
    const two = read();
    expect((await openLink(two.link)).status).toBe(200);
    expect((await enter(two.code)).status).toBe(401);
  });

  it("a code is no use on another phone, or past its time", async () => {
    twilio();
    await ask("555 201 0124");
    const code = texts[0].CustomCode;
    expect((await enter(code, "someone-else")).status).toBe(401);
    expect((await call("/v1/signin", { body: { code } })).status).toBe(401);
    await env.DB.prepare("UPDATE proofs SET expires_at = '2020-01-01T00:00:00.000Z' WHERE subject = '+15552010124'").run();
    expect((await enter(code)).status).toBe(401);
  });

  it("five wrong tries kill a code, even sent all at once, and a new one starts over", async () => {
    twilio();
    await ask("555 201 0125", { verifier: "guesser" });
    const code = texts[0].CustomCode;
    const tries = await Promise.all(Array.from({ length: 5 }, () => enter(wrong(code), "guesser")));
    expect(tries.map((t) => t.body.error.code)).toEqual(Array(5).fill("wrong_code"));
    expect((await enter(code, "guesser")).status).toBe(401);
    await ask("555 201 0125", { verifier: "guesser" });
    expect((await enter(texts.at(-1)!.CustomCode, "guesser")).status).toBe(200);
  });

  it("keeps neither the code nor the link", async () => {
    twilio();
    await ask("555 201 0126");
    const row = JSON.stringify(await env.DB.prepare("SELECT * FROM proofs WHERE subject = '+15552010126'").first());
    expect(row).not.toContain(texts[0].CustomCode);
  });

  it("checks what was typed, limits texts to one number, and says when texting is off", async () => {
    twilio();
    expect((await ask("poop")).body.error.code).toBe("invalid_contact");
    expect((await ask("+44 20 7946 0123")).body.error.code).toBe("cannot_text");
    expect((await call("/v1/signin/code", { env: twilioEnv, body: { to: phone } })).body.error.code).toBe("invalid_challenge");
    expect((await ask(phone, { env })).body.error.code).toBe("text_unavailable");
    expect(texts).toHaveLength(0);
    await env.DB.prepare("DELETE FROM rate_limits").run();
    for (let i = 0; i < 5; i++) expect((await ask("555 201 0127")).status).toBe(202);
    expect((await ask("555 201 0127")).status).toBe(429);
    expect(texts).toHaveLength(5);
  });

  it("stops texting for the day once everyone's texts reach the cap, and email still works", async () => {
    twilio();
    const key = `text-day:all:${Math.floor(Date.now() / 86_400_000)}`;
    await env.DB.prepare("INSERT OR REPLACE INTO rate_limits (key, count, expires_at) VALUES (?1, 300, 9999999999)").bind(key).run();
    vi.spyOn(console, "error").mockImplementation(() => {});
    expect((await ask("555 201 0128")).body.error.code).toBe("text_unavailable");
    expect(texts).toHaveLength(0);
    expect((await ask("cap@example.com", { env: mailbox().env as typeof env })).status).toBe(202);
    await env.DB.prepare("DELETE FROM rate_limits WHERE key = ?1").bind(key).run();
  });

  it("asking for another address drops the first one's code, so one phone guesses at one person", async () => {
    twilio();
    await ask("555 201 0130");
    await ask("555 201 0131");
    expect((await enter(texts[0].CustomCode)).status).toBe(401);
    expect((await enter(texts[1].CustomCode)).status).toBe(200);
  });

  it("older builds, and an address with ten codes today, get only the link", async () => {
    const box = mailbox();
    await call("/v1/signin/email", { env: box.env as typeof env, body: { email: "old@example.com", challenge: await sha256Hex("phone-secret") } });
    expect(box.sent[0]).toMatchObject({ subject: "Sign in to Poopalz", text: expect.not.stringMatching(/\bcode\b/) });
    await env.DB.prepare("INSERT INTO rate_limits (key, count, expires_at) VALUES (?1, 10, 9999999999)")
      .bind(`code-to-day:${await sha256Hex("busy@example.com")}:${Math.floor(Date.now() / 86_400_000)}`).run();
    expect((await ask("busy@example.com", { env: box.env as typeof env })).status).toBe(202);
    expect(box.sent[1].subject).toBe("Sign in to Poopalz");
    expect((await openLink(/#([\w-]+)/.exec(box.sent[1].text)![1])).status).toBe(200);
  });

  it("counts codes sent and used, and nothing about whose", async () => {
    await env.DB.prepare("DELETE FROM event_counts").run();
    twilio();
    await ask("555 201 0129");
    await enter(texts[0].CustomCode);
    const { results } = await env.DB.prepare("SELECT name, build, count FROM event_counts WHERE name LIKE 'phone_%' ORDER BY name").all();
    expect(results).toEqual([{ name: "phone_code_sent", build: "api", count: 1 }, { name: "phone_code_used", build: "api", count: 1 }]);
    await env.DB.prepare("DELETE FROM event_counts").run();
  });
});

describe("telemetry", () => {
  it("counts an event per day and build, with nothing else in the row", async () => {
    const post = (body: object) => call("/v1/events", { body });
    for (let i = 0; i < 2; i++) expect((await post({ name: "drop_logged", build: "12" })).status).toBe(202);
    const { results } = await env.DB.prepare("SELECT * FROM event_counts WHERE build <> 'api'").all();
    expect(results).toEqual([{ day: new Date().toISOString().slice(0, 10), build: "12", name: "drop_logged", count: 2 }]);
    for (const name of ["bristol_4", "again_w3_loo", "again_w2_details"]) expect((await post({ name, build: "12" })).body.error.code).toBe("invalid_event");
    expect((await post({ name: "again_w2_loo", build: "0" })).status).toBe(202);
    expect((await post({ name: "drop_logged", build: "12", type: "spicy" })).body.error.code).toBe("unexpected_field");
  });

  it("tells PostHog a day's totals once it's over, and never about a poo or a loo", async () => {
    await env.DB.prepare("DELETE FROM shared_counts").run();
    const post = (body: object) => call("/v1/events", { body: { build: "0", ...body } });
    // Older builds say whether somebody had been told about PostHog. Everybody counts the same.
    for (const told of [true, false]) expect((await post({ name: "opened", told })).status).toBe(202);
    for (const name of ["opened", "drop_logged", "details_saved", "badge_earned", "had_company", "push_tapped", "again_w2_loo", "again_w2_app", "try.pooping-lines.plops.tapped", "did.drop-log.worked.under_1s"]) expect((await post({ name })).status).toBe(202);
    const { results } = await env.DB.prepare("SELECT name, count FROM shared_counts ORDER BY name").all();
    expect(results).toEqual([{ name: "again_w2_app", count: 1 }, { name: "opened", count: 3 }]);

    const sent = vi.spyOn(globalThis, "fetch").mockImplementation(async () => new Response("{}"));
    const toPostHog = () => sent.mock.calls.filter(([url]) => String(url).includes("posthog"));
    await worker.scheduled({} as ScheduledController, env);
    expect(toPostHog()).toHaveLength(0);
    await env.DB.prepare("UPDATE shared_counts SET day = '2026-12-01'").run();
    await worker.scheduled({} as ScheduledController, env);
    await worker.scheduled({} as ScheduledController, env);
    expect(toPostHog()).toHaveLength(1);
    const { batch } = JSON.parse(toPostHog()[0][1]!.body as string);
    expect(batch).toMatchObject([{ event: "poopalz_count", distinct_id: "poopalz-app", timestamp: "2026-12-01T12:00:00Z", properties: { name: "again_w2_app", count: 1 } }, { properties: { name: "opened", count: 3 } }]);
    sent.mockRestore();
  });

  it("counts whether a log worked and how long it took, and nothing else about it", async () => {
    const answer = async (name: string) => (await call("/v1/events", { body: { name, build: "0" } })).status;
    for (const name of ["did.drop-log.worked.under_300ms", "did.drop-log.failed.longer"]) expect(await answer(name)).toBe(202);
    for (const name of ["did.drop-log.worked", "did.drop-log.worked.412", "did.drop-log.spicy.under_1s", "did.other.worked.under_1s"]) expect(await answer(name)).toBe(400);
  });

  it("counts only the versions being tried", async () => {
    const answer = async (name: string) => (await call("/v1/events", { body: { name, build: "0" } })).status;
    for (const what of ["shown", "tapped", "logged", "off"]) expect(await answer(`try.pooping-lines.throne-or-sofa.${what}`)).toBe(202);
    for (const name of ["try.pooping-lines.throne-or-sofa.bristol", "try.pooping-lines.mine.shown", "try.other.plops.shown"]) expect(await answer(name)).toBe(400);
  });

  it("keeps a crash report once, for 90 days, and refuses an install ID", async () => {
    const daysAgo = (days: number) => new Date(Date.now() - days * 86_400_000).toISOString();
    await env.DB.prepare("INSERT INTO diagnostics VALUES ('day-91', ?1, '{}'), ('day-89', ?2, '{}')").bind(daysAgo(91), daysAgo(89)).run();
    const kept = async () => (await env.DB.prepare("SELECT id FROM diagnostics ORDER BY id").all()).results;
    // Nobody has to crash for an old one to go.
    await worker.scheduled({} as ScheduledController, env);
    expect(await kept()).toEqual([{ id: "day-89" }]);
    const report = { kind: "crash", diagnosticId: "abcdef12-3456", signal: 11, frames: [{ binaryName: "Poopalz", offsetIntoBinaryTextSegment: 4 }] };
    for (let i = 0; i < 2; i++) expect((await call("/v1/diagnostics", { body: report })).status).toBe(202);
    expect(await kept()).toEqual([{ id: "abcdef12-3456" }, { id: "day-89" }]);
    expect((await call("/v1/diagnostics", { body: { ...report, installId: "abcdefgh" } })).status).toBe(400);
    expect((await call("/v1/diagnostics", { body: { kind: "crash" } })).body.error.code).toBe("invalid_report");
  });

  const fromWeb = { kind: "crash", platform: "web", appVersion: "4ddff0d", osVersion: "iOS 26.2", deviceModel: "Safari 26.2", exceptionType: "TypeError", frames: [{ function: "async Object.react [as onEvent]", file: "index-DzE8fk2a.js", line: 1, column: 48213 }] };
  const fromAndroid = { kind: "crash", platform: "android", appVersion: "1", buildNumber: "1", osVersion: "16", deviceModel: "Pixel 9 Pro (XL)", timestampEnd: "2027-01-02T08:00:00Z", exceptionType: "java.lang.IllegalStateException", frames: [{ function: "com.poopalz.pages.SwiftBrain.reply", file: "Pages.kt", line: 42 }] };
  const fromSwift = { kind: "crash", platform: "android", signal: 5, frames: [{ function: "$s12PoopalzPages5BrainV5reply", file: "libPagesDoor.so", offset: 48_213, buildId: "9f2c41d0" }] };
  const frozen = { kind: "hang", platform: "android", hangDurationMilliseconds: 5000, frames: [] };
  const send = async (report: object) => call("/v1/diagnostics", { body: { diagnosticId: crypto.randomUUID(), ...report } });

  it.each([["a web page", fromWeb], ["Android", fromAndroid], ["the shared Swift on Android", fromSwift], ["a frozen Android app", frozen]])("keeps a report from %s as it came", async (_, report) => {
    const diagnosticId = crypto.randomUUID();
    expect((await send({ diagnosticId, ...report })).status).toBe(202);
    const kept = await env.DB.prepare("SELECT report FROM diagnostics WHERE id = ?1").bind(diagnosticId).first<string>("report");
    expect(JSON.parse(kept!)).toEqual({ diagnosticId, ...report });
  });

  it.each([
    ["an error's message", { ...fromWeb, exceptionType: "TypeError: Mum says hi" }],
    ["a page's address", { ...fromWeb, frames: [{ file: "https://app.poopalz.com/#abcd2345" }] }],
    ["an address in a function's name", { ...fromWeb, frames: [{ function: "at https://app.poopalz.com/#abcd2345" }] }],
    ["an error's first line as a function", { ...fromWeb, frames: [{ function: "TypeError: Mum says hi" }] }],
    ["an invite's code in a function's name", { ...fromWeb, frames: [{ function: "app.poopalz.com/#abcd2345" }] }],
    ["words for a time", { ...fromAndroid, timestampEnd: "Mum says hi" }],
    ["words for a version", { ...fromAndroid, appVersion: "Mum says hi" }],
    ["words in a frame", { ...fromAndroid, frames: [{ file: "Pages.kt", message: "Mum says hi" }] }],
    ["words in a frame's place", { ...fromAndroid, frames: ["Mum says hi"] }],
    ["why it ended, in words", { ...fromAndroid, terminationReason: "Mum says hi" }],
  ])("refuses a web or Android report with %s", async (_, report) => {
    expect((await send(report)).body.error.code).toBe("invalid_report");
  });
});

it("a report emails whoever looks after reports, and a plain block doesn't", async () => {
  const [a, b, d] = [await account(), await account(), await account()];
  await palUp(a, b);
  await palUp(a, d);
  const box = mailbox();
  await call("/v1/drops", { token: b.token, body: { type: "pizza", to: "all", words: "Mum says hi" } });
  const [{ id: drop }] = (await call("/v1/feed", { token: a.token })).body.items;
  await env.DB.prepare("UPDATE drops SET at = '2026-01-01T00:00:00.000Z' WHERE id = ?1").bind(drop).run();
  for (let n = 0; n < 11; n++) await call("/v1/drops", { token: b.token, body: { type: "pizza", to: "all", words: `Another ${n}` } });
  await call("/v1/blocks", { token: a.token, env: box.env, body: { id: d.id } });
  expect(box.sent).toHaveLength(0);
  await call("/v1/blocks", { token: a.token, env: box.env, body: { id: b.id, report: true, drop } });
  expect(box.sent).toMatchObject([{ to: "hello@poopalz.com", text: expect.stringMatching(/REPORTED .* Mum says hi/) }]);
});

it("a report whose email fails is still in the table", async () => {
  const [a, b] = [await account(), await account()];
  await palUp(a, b);
  vi.spyOn(console, "error").mockImplementation(() => {});
  const down = { ...mailbox().env, EMAIL: { send: () => Promise.reject(new Error("down")) } };
  expect((await call("/v1/blocks", { token: a.token, env: down, body: { id: b.id, report: true } })).status).toBe(201);
  const row = await env.DB.prepare("SELECT blocked_id FROM blocks WHERE account_id = ?1 AND reported_at IS NOT NULL").bind(a.id).first();
  expect(row).toEqual({ blocked_id: b.id });
});

describe("mail to support", () => {
  const arrives = (e: object, raw = "From: Pat <pat@example.com>\r\nSubject: =?utf-8?q?Caf=C3=A9?=\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Transfer-Encoding: base64\r\n\r\nSGkgdGhlcmU=\r\n") => {
    const forward = vi.fn(async () => ({ messageId: "1" }));
    const message = { from: "bounces@example.com", raw: new Response(raw).body!, forward };
    return { forward, done: worker.email(message, { ...env, ...e, REPORTS_TO: "helper@example.com", OWNER_EMAIL: "owner@example.com" }) };
  };

  it("tells the helper from our own address, and passes the original to the owner", async () => {
    const box = mailbox();
    const { forward, done } = arrives(box.env);
    await done;
    expect(box.sent).toEqual([{
      from: { email: "hello@poopalz.com", name: "Poopalz support" }, to: "helper@example.com", replyTo: "pat@example.com", subject: "Café",
      text: "From: pat@example.com\n\nHi there",
    }]);
    expect(forward).toHaveBeenCalledExactlyOnceWith("owner@example.com");
  });

  it("doesn't send the helper their own mail back", async () => {
    const box = mailbox();
    const { forward, done } = arrives(box.env, "From: Helper <Helper@example.com>\r\nSubject: Re: A pal was reported\r\n\r\nDone\r\n");
    await done;
    expect(box.sent).toHaveLength(0);
    expect(forward).toHaveBeenCalledExactlyOnceWith("owner@example.com");
  });

  it("still reaches the owner when the helper can't be told, and fails so it's sent again", async () => {
    const { forward, done } = arrives({ ...mailbox().env, EMAIL: { send: () => Promise.reject(new Error("down")) } });
    await expect(done).rejects.toThrow("down");
    expect(forward).toHaveBeenCalledOnce();
  });
});

describe("signing in with Google", () => {
  it("someone new makes an account, and a new phone or their Gmail address finds it", async () => {
    const email = `g-${crypto.randomUUID()}@gmail.com`;
    const first = await google("g-1", { email });
    expect(first.body).toEqual({ proof: expect.any(String), foundBy: ["email"] });
    const made = await signUp(first.body.proof);
    expect(made.body.signIns).toEqual(["google", "email"]);
    expect((await google("g-1", { email })).body.me).toMatchObject({ id: made.body.id, signIns: ["email", "google"] });
    vi.restoreAllMocks();
    expect((await openLink(await emailLink(email))).body.me.id).toBe(made.body.id);
  });

  it("opens the account an iPhone made with the same Gmail address, and no other address", async () => {
    const [gmail, other] = [`h-${crypto.randomUUID()}@gmail.com`, `h-${crypto.randomUUID()}@example.com`];
    const made = await signUp((await apple("a-with-gmail", { email: gmail })).body.proof);
    expect((await google("g-2", { email: gmail })).body.me).toMatchObject({ id: made.body.id, signIns: ["apple", "email", "google"] });
    await signUp((await apple("a-with-other", { email: other })).body.proof);
    expect((await google("g-3", { email: other })).body).toEqual({ proof: expect.any(String), foundBy: [] });
  });

  it("asks whoever invited their address to be pals", async () => {
    const email = `i-${crypto.randomUUID()}@gmail.com`;
    const inviter = (await signUp(await newProof())).body;
    const e = { ...env, CONTACT_PEPPER: "p" };
    const { code } = (await call("/v1/invites", { token: inviter.token, env: e, body: {} })).body.invite;
    await call(`/v1/invites/${code}/sent`, { token: inviter.token, env: e, body: { toHash: await sha256Hex(email) } });
    const { proof } = (await google("g-4", { email })).body;
    const made = await call("/v1/accounts", { env: e, body: { name: "Sam", proof } });
    expect((await call("/v1/pals", { token: made.body.token })).body.requests.map((r: { id: string }) => r.id)).toEqual([inviter.id]);
  });

  it("is off without a client ID", async () => {
    expect((await call("/v1/signin", { env: { ...env, GOOGLE_CLIENT_ID: undefined }, body: { google: { idToken: "x", nonce: "raw" } } })).body.error.code).toBe("google_unavailable");
  });
});
