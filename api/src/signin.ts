import { accountFor, identityRows, keepProof, newSecret, normalizeEmail, prove, revokeAppleToken, sendSignIn, type Proof, type SignIn } from "app-services";
import { authenticate, bearer, later, me, type Account, type Ctx } from "./context";
import { claimInvites } from "./findpals";
import { ApiError, json, nowIso, onlyKeys, readJson, sha256Hex } from "./http";
import { fromWebApp, linkHost } from "./web";

const BUNDLE_ID = "com.poopalz.app";

/** What app-services needs from us to sign people in. A way whose settings are missing is off. */
export function signInWith({ env, exec, request }: Pick<Ctx, "env" | "exec" | "request">): SignIn {
  const { APPLE_KEY_ID, APPLE_KEY_P8: privateKey, APNS_TEAM_ID: teamId, EMAIL, EMAIL_FROM } = env;
  const { TWILIO_KEY_SID: keySid, TWILIO_KEY_SECRET: keySecret, TWILIO_VERIFY_SERVICE: serviceSid, TWILIO_VERIFY_TEMPLATE: templateSid, TEXT_RELAY: relay } = env;
  return {
    app: "Poopalz",
    browser: fromWebApp(request),
    db: env.DB,
    exec,
    secret: env.CONTACT_PEPPER,
    appId: env.APP_ATTEST_ID,
    email: EMAIL && EMAIL_FROM ? { linkHost: linkHost(request), send: (to, mail) => EMAIL.send({ from: { email: EMAIL_FROM, name: "Poopalz" }, to, ...mail }) } : null,
    text: keySid && keySecret && serviceSid ? { keySid, keySecret, serviceSid, templateSid, relay } : null,
    apple: { clientIds: [BUNDLE_ID], key: APPLE_KEY_ID && privateKey && teamId ? { keyId: APPLE_KEY_ID, privateKey, teamId, clientId: BUNDLE_ID } : null },
    google: env.GOOGLE_CLIENT_ID ? { clientIds: [env.GOOGLE_CLIENT_ID] } : null,
  };
}

/** The email address or phone number a sign-in proved, which a pal could have for them. Apple and Google can leave it out. */
export const addressOf = (proof: Proof): string | null => (proof.kind === "email" || proof.kind === "phone" ? proof.subject : proof.email);

/**
 * Moves an account made before sign-in into the one its owner signed in to, so the pals and drops made on this phone
 * come along. Its token opens that account from then on: if the answer never reaches the phone, that's the only one it
 * has, and a refusal makes the app forget the poos it still has to send.
 */
async function merge(db: D1Database, from: string, into: string): Promise<void> {
  const move = (sql: string) => db.prepare(sql).bind(from, into);
  await db.batch([
    move("INSERT OR IGNORE INTO pals (account_id, pal_id, created_at, muted) SELECT ?2, pal_id, created_at, muted FROM pals WHERE account_id = ?1 AND pal_id <> ?2 AND pal_id NOT IN (SELECT blocked_id FROM blocks WHERE account_id = ?2 UNION SELECT account_id FROM blocks WHERE blocked_id = ?2)"),
    move("INSERT OR IGNORE INTO pals (account_id, pal_id, created_at, muted) SELECT account_id, ?2, created_at, muted FROM pals WHERE pal_id = ?1 AND account_id IN (SELECT pal_id FROM pals WHERE account_id = ?2)"),
    move("UPDATE OR IGNORE blocks SET account_id = ?2 WHERE account_id = ?1 AND blocked_id <> ?2"),
    move("UPDATE OR IGNORE blocks SET blocked_id = ?2 WHERE blocked_id = ?1 AND account_id <> ?2"),
    move("DELETE FROM pals WHERE (account_id = ?2 AND pal_id IN (SELECT blocked_id FROM blocks WHERE account_id = ?2 UNION SELECT account_id FROM blocks WHERE blocked_id = ?2)) OR (pal_id = ?2 AND account_id IN (SELECT blocked_id FROM blocks WHERE account_id = ?2 UNION SELECT account_id FROM blocks WHERE blocked_id = ?2)) OR account_id = ?1 OR pal_id = ?1"),
    move("UPDATE OR IGNORE drops SET from_id = ?2 WHERE from_id = ?1"),
    move("UPDATE OR IGNORE drop_recipients SET to_id = ?2 WHERE to_id = ?1"),
    move("UPDATE OR IGNORE reactions SET from_id = ?2 WHERE from_id = ?1"),
    move("UPDATE pictures SET from_id = ?2 WHERE from_id = ?1"),
    move("UPDATE OR IGNORE answers SET account_id = ?2 WHERE account_id = ?1"),
    move("UPDATE OR IGNORE late SET account_id = ?2 WHERE account_id = ?1"),
    move("DELETE FROM late WHERE account_id = ?2 AND drop_id IN (SELECT id FROM drops WHERE from_id = ?2) AND ?1 IS NOT NULL"),
    move("UPDATE accounts SET muzzled = 1 WHERE id = ?2 AND EXISTS (SELECT 1 FROM accounts WHERE id = ?1 AND muzzled = 1)"),
    move("UPDATE devices SET account_id = ?2 WHERE account_id = ?1"),
    // Of two things missed that become one, the newer stays.
    move("DELETE FROM missed WHERE account_id = ?1 AND EXISTS (SELECT 1 FROM missed n WHERE n.account_id = ?2 AND n.from_id = missed.from_id AND n.kind = missed.kind AND n.created_at > missed.created_at)"),
    move("UPDATE OR REPLACE missed SET account_id = ?2 WHERE account_id = ?1 AND from_id <> ?2"),
    move("DELETE FROM missed WHERE from_id = ?1 AND EXISTS (SELECT 1 FROM missed n WHERE n.from_id = ?2 AND n.account_id = missed.account_id AND n.kind = missed.kind AND n.created_at > missed.created_at)"),
    move("UPDATE OR REPLACE missed SET from_id = ?2 WHERE from_id = ?1 AND account_id <> ?2"),
    move("UPDATE accounts SET poo_count = poo_count + (SELECT poo_count FROM accounts WHERE id = ?1) WHERE id = ?2"),
    db.prepare("INSERT INTO sessions (token_hash, account_id, created_at) SELECT token_hash, ?2, ?3 FROM accounts WHERE id = ?1").bind(from, into, nowIso()),
    move("DELETE FROM accounts WHERE id = ?1 AND ?2 IS NOT NULL"),
  ]);
}

/**
 * Signs in with `{apple: {identityToken, nonce, code}}`, `{google: {idToken, nonce}}`, `{code, verifier}` or `{link, verifier}`. A token on the request is the account already on
 * this phone, which the sign-in then belongs to. Someone new gets `{proof}` to make their account with.
 */
export async function postSignIn(c: Ctx): Promise<Response> {
  const db = c.env.DB;
  const proof = await prove(signInWith(c), c.request, await readJson(c.request));
  // Only an account from before sign-in comes along. A phone's Keychain outlives the app, so a token for an account that
  // has a sign-in may be the last owner's.
  const last = bearer(c.request) ? await authenticate(c).catch(() => null) : null;
  const here = last && !(await db.prepare("SELECT 1 AS ok FROM identities WHERE account_id = ?1").bind(last.id).first()) ? last : null;

  const known = await db.prepare("SELECT 1 AS ok FROM identities WHERE kind = ?1 AND subject = ?2").bind(proof.kind, proof.subject).first();
  const id = await accountFor(db, proof);
  const account = id ? await db.prepare("SELECT id, name, handle, invite_code, poo_count, findable FROM accounts WHERE id = ?1").bind(id).first<Account>() : here;
  if (!account) {
    // What a pal could find them by, for the switch in sign-up to say.
    return json({ proof: await keepProof(db, proof), foundBy: proof.kind === "phone" ? ["phone"] : addressOf(proof) ? ["email"] : [] });
  }
  if (!id) await db.batch(identityRows(db, proof, account.id));
  if (!known) await claimInvites(c, account, addressOf(proof));

  if (here?.id === account.id) return json({ token: bearer(c.request), me: await me(c, account) });
  if (here) {
    await merge(db, here.id, account.id);
    account.poo_count += here.poo_count;
  }
  const token = newSecret();
  await db.prepare("INSERT INTO sessions (token_hash, account_id, created_at) VALUES (?1, ?2, ?3)").bind(await sha256Hex(token), account.id, nowIso()).run();
  return json({ token, me: await me(c, account) });
}

/** One field: `to` is a phone number or an email address, however it was typed. */
export async function postSignInCode(c: Ctx): Promise<Response> {
  const body = await readJson(c.request);
  onlyKeys(body, ["to", "challenge"]);
  await sendSignIn(signInWith(c), c.request, body.to, body.challenge);
  return json({ ok: true }, 202);
}

/** The email-only way that builds before the one field use. Their email has only the link. */
export async function postSignInEmail(c: Ctx): Promise<Response> {
  const body = await readJson(c.request);
  onlyKeys(body, ["email", "challenge"]);
  const address = normalizeEmail(body.email);
  if (!address) throw new ApiError(400, "invalid_email", "That doesn't look like an email address.");
  await sendSignIn(signInWith(c), c.request, address, body.challenge, true);
  return json({ ok: true }, 202);
}

/** Signs this phone out, and stops pushes to it. The account, and any other phone, stays. */
export async function deleteSession(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const hash = await sha256Hex(bearer(c.request)!);
  await c.env.DB.batch([
    c.env.DB.prepare("DELETE FROM sessions WHERE token_hash = ?1").bind(hash),
    c.env.DB.prepare("DELETE FROM devices WHERE apns_token = ?1 AND account_id = ?2").bind(c.url.searchParams.get("device") ?? "", account.id),
    c.env.DB.prepare("UPDATE accounts SET token_hash = ?1 WHERE id = ?2 AND token_hash = ?3").bind(await sha256Hex(newSecret()), account.id, hash),
  ]);
  return json({ ok: true });
}

/** Tells Apple the account is gone, which Apple asks of every app that signs people in with it. */
export async function revokeSignIns(c: Ctx, accountId: string): Promise<void> {
  const key = signInWith(c).apple?.key;
  if (!key) return;
  const { results } = await c.env.DB.prepare("SELECT refresh_token FROM identities WHERE account_id = ?1 AND refresh_token IS NOT NULL")
    .bind(accountId)
    .all<{ refresh_token: string }>();
  for (const row of results) later(c, () => revokeAppleToken(row.refresh_token, key));
}
