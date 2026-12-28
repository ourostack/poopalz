import { beforeEach, describe, expect, it } from "vitest";
import { signedText } from "../src/attest";
import { base64url, sha256Hex } from "../src/http";
import real from "./real-attestation.json";
import { account, call, env, newProof } from "./helpers";

const APP = "743GT2AJ24.com.poopalz.app";
const db = env.DB;
const base64 = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes));
const text = (s: string) => new TextEncoder().encode(s);
const sha256 = async (bytes: Uint8Array) => new Uint8Array(await crypto.subtle.digest("SHA-256", bytes));

async function counts(): Promise<Record<string, number>> {
  const { results } = await db.prepare("SELECT name, count FROM event_counts WHERE name LIKE 'proof_%'").all<{ name: string; count: number }>();
  return Object.fromEntries(results.map(({ name, count }) => [name, count]));
}

const challenge = async () => (await call("/v1/app/challenge", { method: "POST" })).body.challenge as string;

/** A phone whose key we already have. It signs the way the Secure Enclave does. */
async function phone(app = APP) {
  const pair = (await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"])) as CryptoKeyPair;
  const spki = base64(new Uint8Array((await crypto.subtle.exportKey("spki", pair.publicKey)) as ArrayBuffer));
  const key = base64(crypto.getRandomValues(new Uint8Array(32)));
  await db.prepare("INSERT INTO app_keys (key_id, public_key, used_on) VALUES (?1, ?2, ?3)").bind(key, `-----BEGIN PUBLIC KEY-----\n${spki}\n-----END PUBLIC KEY-----`, new Date().toISOString().slice(0, 10)).run();
  let counter = 0;
  return {
    key,
    async sign(path: string, body: unknown, challenged: string): Promise<string> {
      const data = new Uint8Array(37);
      data.set(await sha256(text(app)));
      new DataView(data.buffer).setInt32(33, ++counter);
      const hash = await sha256(text(await signedText(challenged, "POST", path, text(JSON.stringify(body)).buffer as ArrayBuffer)));
      const raw = new Uint8Array(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, pair.privateKey, await sha256(new Uint8Array([...data, ...hash]))));
      const whole = (half: Uint8Array) => {
        let start = 0;
        while (start < 31 && half[start] === 0) start++;
        const kept = [...(half[start] > 127 ? [0] : []), ...half.slice(start)];
        return [2, kept.length, ...kept];
      };
      const pairOf = [...whole(raw.slice(0, 32)), ...whole(raw.slice(32))];
      const signature = [0x30, pairOf.length, ...pairOf];
      const assertion = new Uint8Array([0xa2, 0x69, ...text("signature"), 0x58, signature.length, ...signature, 0x71, ...text("authenticatorData"), 0x58, data.length, ...data]);
      return btoa(JSON.stringify({ key, challenge: challenged, assertion: base64(assertion) }));
    },
  };
}

const signUp = async (proof?: string, body?: unknown) =>
  call("/v1/accounts", { body: body ?? { name: "Ari", proof: await newProof() }, headers: proof === undefined ? {} : { "x-app-proof": proof } });

beforeEach(async () => void (await db.prepare("DELETE FROM event_counts").run()));

describe("a phone's key", () => {
  const realEnv = { ...env, APP_ATTEST_ID: `${real.teamIdentifier}.${real.bundleIdentifier}` };
  const offered = { key: real.keyId, challenge: real.challenge, attestation: real.attestation };
  const give = (value: string) => db.prepare("INSERT OR REPLACE INTO app_challenges (challenge, expires_at) VALUES (?1, '2999-01-01T00:00:00.000Z')").bind(value).run();
  const send = (body: object, e = realEnv) => call("/v1/app/keys", { body, env: e });
  const kept = () => db.prepare("SELECT 1 FROM app_keys WHERE key_id = ?1").bind(real.keyId).first();

  it("is kept when Apple signed for it, and its challenge works once", async () => {
    await give(real.challenge);
    expect((await send(offered)).status).toBe(201);
    expect(await kept()).not.toBeNull();
    expect((await send(offered)).body.error.code).toBe("invalid_attestation");
  });

  it("is counted, taken or refused", async () => {
    await give(real.challenge);
    await send(offered);
    await send(offered);
    expect(await counts()).toEqual({ proof_key_ok: 1, proof_key_wrong: 1 });
  });

  it("is refused for another app, another challenge, another key or a changed certificate", async () => {
    await db.prepare("DELETE FROM app_keys").run();
    const changed = Uint8Array.from(atob(real.attestation), (c) => c.charCodeAt(0));
    changed[400] ^= 1;
    const other = base64url(crypto.getRandomValues(new Uint8Array(32)));
    for (const [body, e] of [
      [offered, env],
      [{ ...offered, challenge: other }, realEnv],
      [{ ...offered, key: base64(new Uint8Array(32)) }, realEnv],
      [{ ...offered, attestation: base64(changed) }, realEnv],
      [{ ...offered, attestation: "not base64!" }, realEnv],
    ] as const) {
      await give(body.challenge);
      const answer = await send(body, e as typeof realEnv);
      expect([answer.status, answer.body.error.code]).toEqual([400, "invalid_attestation"]);
    }
    expect(await kept()).toBeNull();
  });
});

describe("a request's proof", () => {
  it("passes from our app, and not a second time", async () => {
    const body = { name: "Ari", proof: await newProof() };
    const proof = await (await phone()).sign("/v1/accounts", body, await challenge());
    expect((await signUp(proof, body)).status).toBe(201);
    expect(await counts()).toEqual({ proof_account_ok: 1 });

    // The sign-in it carries is spent too, so give that back and leave only the app's proof to notice.
    await db.prepare("INSERT INTO proofs (token_hash, kind, subject, expires_at) VALUES (?1, 'email', 'again@example.com', '2999-01-01T00:00:00.000Z')").bind(await sha256Hex(body.proof)).run();
    expect((await signUp(proof, body)).status).toBe(201);
    expect(await counts()).toEqual({ proof_account_ok: 1, proof_account_replayed: 1 });
  });

  it("is a replay when its challenge was used, or never came from us", async () => {
    const mine = await phone();
    const once = await challenge();
    for (const challenged of [once, once, "made-up"]) {
      const body = { name: "Ari", proof: await newProof() };
      await signUp(await mine.sign("/v1/accounts", body, challenged), body);
    }
    expect(await counts()).toEqual({ proof_account_ok: 1, proof_account_replayed: 2 });
  });

  it("passes when two from one phone arrive the wrong way round", async () => {
    const mine = await phone();
    const bodies = [{ name: "Ari", proof: await newProof() }, { name: "Sam", proof: await newProof() }];
    const proofs = [await mine.sign("/v1/accounts", bodies[0], await challenge()), await mine.sign("/v1/accounts", bodies[1], await challenge())];
    for (const i of [1, 0]) await signUp(proofs[i], bodies[i]);
    expect(await counts()).toEqual({ proof_account_ok: 2 });
  });

  it("is wrong for other words, another route, another app, or nonsense", async () => {
    const body = async () => ({ name: "Ari", proof: await newProof() });
    const mine = await phone();
    const [a, b, c] = [await body(), await body(), await body()];
    await signUp(await mine.sign("/v1/accounts", { ...a, name: "Someone else" }, await challenge()), a);
    await signUp(await mine.sign("/v1/signin", b, await challenge()), b);
    await signUp(await (await phone("743GT2AJ24.com.example.other")).sign("/v1/accounts", c, await challenge()), c);
    await signUp("nonsense");
    await signUp(btoa("{}"));
    expect(await counts()).toEqual({ proof_account_wrong: 5 });
  });

  it("stops nobody who has none, and says which it was", async () => {
    for (const proof of [undefined, "unsupported", "unavailable", "failed", "late"]) expect((await signUp(proof)).status).toBe(201);
    expect(await counts()).toEqual({ proof_account_missing: 1, proof_account_unsupported: 1, proof_account_unavailable: 1, proof_account_failed: 1, proof_account_late: 1 });
  });

  it("stops nobody when checking breaks", async () => {
    const body = { name: "Ari", proof: await newProof() };
    const proof = await (await phone()).sign("/v1/accounts", body, await challenge());
    expect((await call("/v1/accounts", { body, headers: { "x-app-proof": proof }, env: { ...env, APP_ATTEST_ID: undefined } })).status).toBe(201);
    expect(await counts()).toEqual({ proof_account_error: 1 });
  });

  it("tells the app when we don't have its key, so it makes another", async () => {
    const mine = await phone();
    await db.prepare("DELETE FROM app_keys WHERE key_id = ?1").bind(mine.key).run();
    const body = { name: "Ari", proof: await newProof() };
    const answer = await signUp(await mine.sign("/v1/accounts", body, await challenge()), body);
    expect([answer.status, answer.headers.get("x-app-proof")]).toEqual([201, "unknown"]);
  });

  it("is counted for looking people up too, and not when the request fails", async () => {
    const ari = await account();
    await db.prepare("DELETE FROM event_counts").run();
    const body = { hashes: [] };
    const mine = await phone();
    const find = async () => call("/v1/pals/find", { token: ari.token, body, headers: { "x-app-proof": await mine.sign("/v1/pals/find", body, await challenge()) } });
    expect((await find()).status).toBe(200);
    expect((await signUp(undefined, { name: "Ari", proof: "expired" })).status).toBe(401);
    expect(await counts()).toEqual({ proof_find_ok: 1 });
  });
});
