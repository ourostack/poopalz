import { verifyAssertion, verifyAttestation } from "node-app-attest";
import { ApiError, base64url, json, nowIso, onlyKeys, readJson } from "./http";
import { LIMITS, clientIp, enforce } from "./ratelimit";

/**
 * Apple's App Attest: is a request from our app on a real phone? Keep Poopalz out of this file, so our other apps can use it.
 * https://developer.apple.com/documentation/devicecheck/validating-apps-that-connect-to-your-server
 */

export interface AttestEnv {
  DB: D1Database;
  /** The team and bundle id, such as 743GT2AJ24.com.poopalz.app. */
  APP_ATTEST_ID?: string;
}

interface Asked {
  request: Request;
  env: AttestEnv;
  url: URL;
}

export const PROOF_HEADER = "x-app-proof";

/** Why the app says it has no proof: a device that can't make one, Apple or us not answering, Apple or us saying no, or taking too long. */
const NO_PROOF = ["unsupported", "unavailable", "failed", "late"] as const;

/**
 * `unknown` is a key we don't have, so the app should make another. `missing` is no header: an older build, or a script.
 * `error` is a fault of ours.
 */
export type Proven = "ok" | "missing" | "wrong" | "replayed" | "unknown" | "error" | (typeof NO_PROOF)[number];

const CHALLENGE_MS = 10 * 60_000;
export const UNUSED_KEY_DAYS = 90;

const today = () => nowIso().slice(0, 10);

const bytes = (base64: string) => Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));

function appIds(env: AttestEnv): { teamIdentifier: string; bundleIdentifier: string } {
  const id = env.APP_ATTEST_ID ?? "";
  const dot = id.indexOf(".");
  if (dot < 1) throw new Error("APP_ATTEST_ID isn't set");
  return { teamIdentifier: id.slice(0, dot), bundleIdentifier: id.slice(dot + 1) };
}

/** True once for each challenge we gave out. */
async function spend(db: D1Database, challenge: string): Promise<boolean> {
  const { meta } = await db.prepare("DELETE FROM app_challenges WHERE challenge = ?1 AND expires_at > ?2").bind(challenge, nowIso()).run();
  return meta.changes === 1;
}

export async function postChallenge(c: Asked): Promise<Response> {
  await enforce(c.env.DB, [[LIMITS.challengesPerIp, clientIp(c.request)]]);
  const challenge = base64url(crypto.getRandomValues(new Uint8Array(32)));
  await c.env.DB.prepare("INSERT INTO app_challenges (challenge, expires_at) VALUES (?1, ?2)").bind(challenge, new Date(Date.now() + CHALLENGE_MS).toISOString()).run();
  return json({ challenge, seconds: CHALLENGE_MS / 1000 }, 201);
}

/** Keeps a phone's key once Apple's certificate shows our app made it. */
export async function postKey(c: Asked): Promise<Response> {
  const db = c.env.DB;
  const body = await readJson(c.request);
  onlyKeys(body, ["key", "challenge", "attestation"]);
  const { key, challenge, attestation } = body;
  await enforce(db, [[LIMITS.appKeysPerIp, clientIp(c.request)]]);
  const refused = new ApiError(400, "invalid_attestation", "That key isn't from our app.");
  if (typeof key !== "string" || typeof challenge !== "string" || typeof attestation !== "string" || attestation.length > 20_000) throw refused;
  if (!(await spend(db, challenge))) throw refused;
  const ids = appIds(c.env);
  let publicKey: string;
  try {
    ({ publicKey } = verifyAttestation({ attestation: bytes(attestation), challenge, keyId: key, ...ids }));
  } catch (err) {
    console.warn("attestation refused:", (err as Error).message);
    throw refused;
  }
  await db.prepare("INSERT INTO app_keys (key_id, public_key, used_on) VALUES (?1, ?2, ?3) ON CONFLICT(key_id) DO NOTHING").bind(key, publicKey, today()).run();
  return json({ ok: true }, 201);
}

/** What the app signs: the challenge, and the request it goes with. */
export async function signedText(challenge: string, method: string, path: string, body: ArrayBuffer): Promise<string> {
  const hash = [...new Uint8Array(await crypto.subtle.digest("SHA-256", body))].map((b) => b.toString(16).padStart(2, "0")).join("");
  return [challenge, method, path, hash].join("\n");
}

/** Reads a request's proof, leaving its body to be read again. It never throws, so a fault here can't stop anyone. */
export async function checkProof(c: Asked): Promise<Proven> {
  const header = c.request.headers.get(PROOF_HEADER);
  if (!header) return "missing";
  const said = NO_PROOF.find((why) => why === header);
  if (said) return said;
  let sent: { key: string; challenge: string; assertion: Uint8Array };
  try {
    const { key, challenge, assertion } = JSON.parse(atob(header));
    if (typeof key !== "string" || typeof challenge !== "string") return "wrong";
    sent = { key, challenge, assertion: bytes(assertion) };
  } catch {
    return "wrong";
  }
  try {
    const db = c.env.DB;
    const ids = appIds(c.env);
    const known = await db.prepare("SELECT public_key FROM app_keys WHERE key_id = ?1").bind(sent.key).first<{ public_key: string }>();
    if (!known) return "unknown";
    const payload = await signedText(sent.challenge, c.request.method, c.url.pathname, await c.request.clone().arrayBuffer());
    try {
      verifyAssertion({ assertion: sent.assertion, payload, publicKey: known.public_key, signCount: 0, ...ids });
    } catch {
      return "wrong";
    }
    // The challenge works once, and that alone stops a copy. Apple also suggests refusing a count that didn't go up, but
    // two requests from one phone can arrive the wrong way round.
    if (!(await spend(db, sent.challenge))) return "replayed";
    await db.prepare("UPDATE app_keys SET used_on = ?2 WHERE key_id = ?1").bind(sent.key, today()).run();
    return "ok";
  } catch (err) {
    console.error("app proof", err);
    return "error";
  }
}
