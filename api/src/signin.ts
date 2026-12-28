import { exchangeAppleCode, revokeAppleToken, verifyAppleIdentity, type AppleSignInKey } from "./account";
import { canText, createSignIn, hashCode, newSecret, normalizeEmail, readContact, reportTextUsed, signInEmail, textCode, type Contact, type TextSender } from "./contact";
import { authenticate, bearer, later, me, type Account, type Ctx } from "./context";
import type { Env } from "./env";
import { claimInvites } from "./findpals";
import { ApiError, json, nowIso, onlyKeys, readJson, sha256Hex } from "./http";
import { LIMITS, allows, clientIp, enforce } from "./ratelimit";
import { addOne } from "./telemetry";

const BUNDLE_ID = "com.poopalz.app";
const LINK_HOST = "poopalz.com";
const SIGNUP_MINUTES = 60;
/** How many codes a phone may try for one it asked for. Guessing right in five goes is a 1 in 200,000 chance. */
const CODE_TRIES = 5;

/** Someone Apple vouched for, or whoever got the code or link sent to an address or phone number. */
interface Proof {
  kind: "apple" | Contact["kind"];
  subject: string;
  email: string | null;
  refresh_token: string | null;
}

const proofExpired = () => new ApiError(401, "proof_expired", "That sign-in ran out. Ask for a new one.");

function appleKey(env: Env): AppleSignInKey | null {
  const { APPLE_KEY_ID: keyId, APPLE_KEY_P8: privateKey, APNS_TEAM_ID: teamId } = env;
  return keyId && privateKey && teamId ? { keyId, privateKey, teamId, clientId: BUNDLE_ID } : null;
}

function textSender(env: Env): TextSender | null {
  const { TWILIO_KEY_SID: keySid, TWILIO_KEY_SECRET: keySecret, TWILIO_VERIFY_SERVICE: serviceSid, TWILIO_VERIFY_TEMPLATE: templateSid, TEXT_RELAY: relay } = env;
  return keySid && keySecret && serviceSid ? { keySid, keySecret, serviceSid, templateSid, relay } : null;
}

/** Reads a proof and leaves it, so picking a taken handle doesn't cost a new sign-in. */
export async function openProof(db: D1Database, token: unknown): Promise<Proof> {
  if (typeof token !== "string") throw proofExpired();
  const proof = await db
    .prepare("SELECT kind, subject, email, refresh_token FROM proofs WHERE token_hash = ?1 AND challenge IS NULL AND expires_at > ?2")
    .bind(await sha256Hex(token), nowIso())
    .first<Proof>();
  if (!proof) throw proofExpired();
  return proof;
}

/** Makes a proof this account's way in, and spends it. An address Apple verified opens the same account by email. */
export function identityRows(db: D1Database, proof: Proof, accountId: string): D1PreparedStatement[] {
  const insert = "INTO identities (kind, subject, account_id, refresh_token, created_at) VALUES (?1, ?2, ?3, ?4, ?5)";
  const rows = [db.prepare(`INSERT ${insert}`).bind(proof.kind, proof.subject, accountId, proof.refresh_token, nowIso())];
  if (proof.kind === "apple" && proof.email) {
    rows.push(db.prepare(`INSERT OR IGNORE ${insert}`).bind("email", proof.email, accountId, null, nowIso()));
  }
  rows.push(db.prepare("DELETE FROM proofs WHERE kind = ?1 AND subject = ?2").bind(proof.kind, proof.subject));
  return rows;
}

async function appleProof(c: Ctx, apple: Record<string, unknown>): Promise<Proof> {
  onlyKeys(apple, ["identityToken", "nonce", "code"]);
  const identity = await verifyAppleIdentity(
    { identityToken: String(apple.identityToken ?? ""), rawNonce: String(apple.nonce ?? "") },
    { clientIds: [BUNDLE_ID] },
  );
  const key = appleKey(c.env);
  if (!key) console.error("APPLE_KEY_ID or APPLE_KEY_P8 is missing: this sign-in can't be revoked when its account goes");
  const refresh = key && typeof apple.code === "string" ? await exchangeAppleCode(apple.code, key).catch(() => null) : null;
  const email = identity.isPrivateEmail ? null : normalizeEmail(identity.email);
  return { kind: "apple", subject: identity.sub, email, refresh_token: refresh };
}

/**
 * A link works once, and only on the phone that asked for it. Otherwise someone could send you a link to their own
 * address, and tapping it would tie your account to them.
 */
async function spendLink(db: D1Database, link: unknown, verifier: unknown): Promise<Proof> {
  if (typeof link !== "string" || typeof verifier !== "string") throw proofExpired();
  const proof = await db
    .prepare("DELETE FROM proofs WHERE token_hash = ?1 AND challenge = ?2 AND expires_at > ?3 RETURNING kind, subject, email, refresh_token")
    .bind(await sha256Hex(link), await sha256Hex(verifier), nowIso())
    .first<Proof>();
  if (!proof) throw new ApiError(401, "proof_expired", "That link is used up, or it was for another phone. Ask for a new one here.");
  return proof;
}

/**
 * A code works once, only on the phone that asked for it, and only for the first few tries. The try is counted in the
 * same transaction, before the check, so guesses sent all at once don't get more.
 */
async function spendCode(env: Env, code: unknown, verifier: unknown): Promise<Proof> {
  const { DB: db, CONTACT_PEPPER: secret } = env;
  if (typeof code !== "string" || typeof verifier !== "string" || !secret) throw proofExpired();
  const challenge = await sha256Hex(verifier);
  const [, spent] = await db.batch<Proof>([
    db.prepare("UPDATE proofs SET tries = tries + 1 WHERE challenge = ?1").bind(challenge),
    db
      .prepare("DELETE FROM proofs WHERE challenge = ?1 AND code_hash = ?2 AND tries <= ?3 AND expires_at > ?4 RETURNING kind, subject, email, refresh_token")
      .bind(challenge, await hashCode(secret, code, challenge), CODE_TRIES, nowIso()),
  ]);
  const proof = spent.results[0];
  if (!proof) throw new ApiError(401, "wrong_code", "That code didn't work. Check it, or send a new one.");
  return proof;
}

const ACCOUNT = "SELECT a.id, a.name, a.handle, a.invite_code, a.poo_count, a.findable FROM accounts a JOIN identities i ON i.account_id = a.id WHERE i.kind = ?1 AND i.subject = ?2";

/**
 * Moves an account made before sign-in into the one its owner signed in to, so the pals and drops made on this phone
 * come along.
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
    move("UPDATE accounts SET muzzled = 1 WHERE id = ?2 AND EXISTS (SELECT 1 FROM accounts WHERE id = ?1 AND muzzled = 1)"),
    move("UPDATE devices SET account_id = ?2 WHERE account_id = ?1"),
    move("UPDATE OR REPLACE missed SET account_id = ?2 WHERE account_id = ?1 AND from_id <> ?2"),
    move("UPDATE OR REPLACE missed SET from_id = ?2 WHERE from_id = ?1 AND account_id <> ?2"),
    move("UPDATE accounts SET poo_count = poo_count + (SELECT poo_count FROM accounts WHERE id = ?1) WHERE id = ?2"),
    move("DELETE FROM accounts WHERE id = ?1 AND ?2 IS NOT NULL"),
  ]);
}

/**
 * Signs in with `{apple: {identityToken, nonce, code}}`, `{code, verifier}` or `{link, verifier}`. A token on the request is the account already on
 * this phone, which the sign-in then belongs to. Someone new gets `{proof}` to make their account with.
 */
export async function postSignIn(c: Ctx): Promise<Response> {
  const body = await readJson(c.request);
  onlyKeys(body, ["apple", "code", "link", "verifier"]);
  const db = c.env.DB;
  await enforce(db, [[LIMITS.signInsPerIp, clientIp(c.request)]]);
  // Only an account from before sign-in comes along. A phone's Keychain outlives the app, so a token for an account that
  // has a sign-in may be the last owner's.
  const last = bearer(c.request) ? await authenticate(c).catch(() => null) : null;
  const here = last && !(await db.prepare("SELECT 1 AS ok FROM identities WHERE account_id = ?1").bind(last.id).first()) ? last : null;
  const apple = body.apple && typeof body.apple === "object" ? (body.apple as Record<string, unknown>) : null;
  const proof = apple ? await appleProof(c, apple) : body.code !== undefined ? await spendCode(c.env, body.code, body.verifier) : await spendLink(db, body.link, body.verifier);
  const sender = proof.kind === "phone" && textSender(c.env);
  if (sender) later(c, () => reportTextUsed(sender, proof.subject));
  // Codes sent against codes used: how we'd notice texts going missing.
  if (body.code !== undefined) later(c, () => addOne(db, `${proof.kind}_code_used`));

  const known = await db.prepare(ACCOUNT).bind(proof.kind, proof.subject).first<Account>();
  const account = known ?? (proof.email ? await db.prepare(ACCOUNT).bind("email", proof.email).first<Account>() : null) ?? here;
  if (account && !known) {
    await db.batch(identityRows(db, proof, account.id));
    await claimInvites(c, account, proof.kind === "apple" ? proof.email : proof.subject);
  }
  if (known && proof.refresh_token) {
    await db.prepare("UPDATE identities SET refresh_token = ?1 WHERE kind = 'apple' AND subject = ?2").bind(proof.refresh_token, proof.subject).run();
  }
  if (!account) {
    const token = newSecret();
    await db
      .prepare("INSERT INTO proofs (token_hash, kind, subject, email, refresh_token, expires_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6)")
      .bind(await sha256Hex(token), proof.kind, proof.subject, proof.email, proof.refresh_token, new Date(Date.now() + SIGNUP_MINUTES * 60_000).toISOString())
      .run();
    // What a pal could find them by, for the switch in sign-up to say.
    return json({ proof: token, foundBy: proof.kind !== "apple" ? [proof.kind] : proof.email ? ["email"] : [] });
  }

  if (here?.id === account.id) return json({ token: bearer(c.request), me: await me(c, account) });
  if (here) {
    await merge(db, here.id, account.id);
    account.poo_count += here.poo_count;
  }
  const token = newSecret();
  await db.prepare("INSERT INTO sessions (token_hash, account_id, created_at) VALUES (?1, ?2, ?3)").bind(await sha256Hex(token), account.id, nowIso()).run();
  return json({ token, me: await me(c, account) });
}

const textUnavailable = () => new ApiError(503, "text_unavailable", "Texting is taking a break. Use your email for now.");

/**
 * Emails a code and a link, or texts a code. The answer is the same whether or not there's an account. `linkOnly` is for
 * builds with nowhere to type a code.
 */
async function sendSignIn(c: Ctx, to: Contact, challenge: unknown, linkOnly = false): Promise<Response> {
  if (typeof challenge !== "string" || !/^[0-9a-f]{64}$/.test(challenge)) {
    throw new ApiError(400, "invalid_challenge", "challenge must be the SHA-256 of a secret, in hex.");
  }
  const { DB: db, EMAIL, EMAIL_FROM, CONTACT_PEPPER: secret } = c.env;
  const sender = textSender(c.env);
  if (to.kind === "phone") {
    if (!canText(to.address)) throw new ApiError(400, "cannot_text", "We can only text US and Canadian numbers so far. Use your email.");
    if (!sender || !secret) throw textUnavailable();
  } else if (!EMAIL || !EMAIL_FROM) {
    throw new ApiError(503, "email_unavailable", "Email sign-in is taking a break. Use Apple for now.");
  }
  const address = await sha256Hex(to.address);
  await enforce(db, [
    [LIMITS.codesPerIp, clientIp(c.request)],
    [LIMITS.codesPerAddress, address],
  ]);
  if (to.kind === "phone") {
    await enforce(db, [
      [LIMITS.textsPerIpDay, clientIp(c.request)],
      [LIMITS.codesPerAddressDay, address],
    ]);
    if (!(await allows(db, [[LIMITS.textsPerDay, "all"]]))) {
      console.error("sign-in texts reached the day's cap");
      throw textUnavailable();
    }
  }
  const withCode = to.kind === "phone" || (!linkOnly && !!secret && (await allows(db, [[LIMITS.codesPerAddressDay, address], [LIMITS.emailedCodesPerDay, "all"]])));
  const message = await createSignIn(LINK_HOST, secret ?? "", challenge);
  await db.batch([
    // One phone signs in with one address at a time, so a guess is only ever a guess at one person's code.
    db.prepare("DELETE FROM proofs WHERE challenge = ?1 AND subject <> ?2").bind(challenge, to.address),
    db
      .prepare("INSERT INTO proofs (token_hash, code_hash, kind, subject, challenge, expires_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6)")
      .bind(message.tokenHash, withCode ? message.codeHash : null, to.kind, to.address, challenge, message.expiresAt.toISOString()),
  ]);
  if (to.kind === "phone") {
    await textCode(sender!, to.address, message.code);
  } else {
    try {
      await EMAIL!.send({ from: { email: EMAIL_FROM!, name: "Poopalz" }, to: to.address, ...signInEmail("Poopalz", { url: message.url, code: withCode ? message.code : undefined }) });
    } catch (err) {
      const why = (err as { code?: string }).code ?? "unknown";
      console.error("sign-in email failed", why);
      // Cloudflare blocks an address after a spam complaint or a bounce, for good if the mailbox doesn't exist.
      if (why === "E_RECIPIENT_SUPPRESSED") throw new ApiError(400, "cannot_email", "We can't send email to that address. Check it for typos, or sign in another way.");
      throw new ApiError(502, "email_failed", "That email didn't go out. Try again.");
    }
  }
  if (withCode) later(c, () => addOne(db, `${to.kind}_code_sent`));
  return json({ ok: true }, 202);
}

/** One field: `to` is a phone number or an email address, however it was typed. */
export async function postSignInCode(c: Ctx): Promise<Response> {
  const body = await readJson(c.request);
  onlyKeys(body, ["to", "challenge"]);
  const to = readContact(body.to);
  if (!to) throw new ApiError(400, "invalid_contact", "That doesn't look like a phone number or an email address.");
  return sendSignIn(c, to, body.challenge);
}

/** The email-only way that builds before the one field use. Their email has only the link. */
export async function postSignInEmail(c: Ctx): Promise<Response> {
  const body = await readJson(c.request);
  onlyKeys(body, ["email", "challenge"]);
  const address = normalizeEmail(body.email);
  if (!address) throw new ApiError(400, "invalid_email", "That doesn't look like an email address.");
  return sendSignIn(c, { kind: "email", address }, body.challenge, true);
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
  const key = appleKey(c.env);
  if (!key) return;
  const { results } = await c.env.DB.prepare("SELECT refresh_token FROM identities WHERE account_id = ?1 AND refresh_token IS NOT NULL")
    .bind(accountId)
    .all<{ refresh_token: string }>();
  for (const row of results) later(c, () => revokeAppleToken(row.refresh_token, key));
}
