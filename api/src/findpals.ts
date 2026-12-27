import { authenticate, notify, type Account, type Ctx } from "./context";
import type { Env } from "./env";
import { ApiError, hmacHex, json, nowIso, onlyKeys, readJson, sha256Hex } from "./http";
import { buildPalPush } from "./push";
import { LIMITS, clientIp, enforce } from "./ratelimit";

const HASH = /^[0-9a-f]{64}$/;

/**
 * What we keep for an email or a number: an HMAC, under a secret that isn't in the database, of the SHA-256 the app sends.
 * A leaked database alone can't be checked against a list of addresses, or against every number there is. It's still not anonymous, so never call it that.
 */
async function keep(env: Env, sha256: string): Promise<string> {
  if (!env.CONTACT_PEPPER) throw new ApiError(503, "find_unavailable", "Finding pals is taking a break. Send them your link instead.");
  return hmacHex(env.CONTACT_PEPPER, sha256);
}

/** The hash to keep on an invite, or null when there's none in `field`. */
export async function invitedHash(env: Env, sent: unknown, field: string): Promise<string | null> {
  if (sent === undefined) return null;
  if (typeof sent !== "string" || !HASH.test(sent)) throw new ApiError(400, "invalid_hash", `${field} must be a SHA-256 in hex.`);
  return env.CONTACT_PEPPER ? keep(env, sent) : null;
}

/** Every pal who invited this email or number asks to be its account's pal, however the app was installed, and hears they're here. `code` is for one invite only. */
export async function claimInvites(c: Ctx, account: { id: string; name: string }, address: string | null, code: string | null = null): Promise<void> {
  if (!address || !c.env.CONTACT_PEPPER) return;
  const column = address.includes("@") ? "to_hash" : "to_phone_hash";
  const { results } = await c.env.DB.prepare(
    `INSERT OR IGNORE INTO requests (from_id, to_id, created_at, code)
     SELECT account_id, ?1, ?2, MIN(code) FROM invites WHERE ${column} = ?3 AND joined_id IS NULL AND account_id <> ?1 AND (?4 IS NULL OR code = ?4)
       AND NOT EXISTS (SELECT 1 FROM pals WHERE account_id = ?1 AND pal_id = invites.account_id)
       AND NOT EXISTS (SELECT 1 FROM blocks WHERE (account_id = ?1 AND blocked_id = invites.account_id) OR (account_id = invites.account_id AND blocked_id = ?1))
     GROUP BY account_id RETURNING from_id AS id`,
  ).bind(account.id, nowIso(), await keep(c.env, await sha256Hex(address)), code).all<{ id: string }>();
  if (results.length > 0) notify(c, results.map((row) => row.id), account.id, { kind: "signup" }, (line) => buildPalPush(account, "signup", line));
}

/** An invite whose phone was offline when the text went: whoever joined with it in the meantime is asked now. */
export async function claimLateInvite(c: Ctx, code: string, hashes: (string | null)[]): Promise<void> {
  const { results } = await c.env.DB.prepare(
    `SELECT a.id, a.name, i.subject FROM invites v JOIN identities i ON i.created_at >= v.created_at JOIN accounts a ON a.id = i.account_id
     WHERE v.code = ?1 AND v.created_at > ?2 AND i.kind IN ('email', 'phone')`,
  ).bind(code, new Date(Date.now() - 7 * 86_400_000).toISOString()).all<{ id: string; name: string; subject: string }>();
  for (const who of results) if (hashes.includes(await keep(c.env, await sha256Hex(who.subject)))) await claimInvites(c, who, who.subject, code);
}

/** Turns "Let pals find me" on or off. Off deletes the hashes. Older builds only say it finds you by email, so `byPhone` is for those that say more. */
export async function setFindable(c: Ctx, account: Pick<Account, "id" | "findable">, on: unknown, byPhone: unknown = false): Promise<void> {
  if (typeof on !== "boolean") throw new ApiError(400, "invalid_findable", "findable must be true or false.");
  if (typeof byPhone !== "boolean") throw new ApiError(400, "invalid_findable", "byPhone must be true or false.");
  const db = c.env.DB;
  const rows = [db.prepare("DELETE FROM findable_emails WHERE account_id = ?1").bind(account.id)];
  if (on) {
    const ways = await db.prepare("SELECT subject FROM identities WHERE account_id = ?1 AND (kind = 'email' OR (kind = 'phone' AND ?2))").bind(account.id, byPhone ? 1 : 0).all<{ subject: string }>();
    for (const { subject } of ways.results) {
      rows.push(db.prepare("INSERT OR REPLACE INTO findable_emails (hash, account_id) VALUES (?1, ?2)").bind(await keep(c.env, await sha256Hex(subject)), account.id));
    }
  }
  account.findable = on ? 1 : 0;
  await db.batch([...rows, db.prepare("UPDATE accounts SET findable = ?1 WHERE id = ?2").bind(account.findable, account.id)]);
}

/** Which of the people you picked are here and want to be found. What you send is checked and never stored. */
export async function findPals(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const body = await readJson(c.request);
  onlyKeys(body, ["hashes"]);
  const hashes = body.hashes;
  if (!Array.isArray(hashes) || hashes.length > 50 || !hashes.every((h) => typeof h === "string" && HASH.test(h))) {
    throw new ApiError(400, "invalid_hash", "hashes must be up to 50 SHA-256s in hex.");
  }
  await enforce(c.env.DB, [
    [LIMITS.findsPerAccount, account.id],
    [LIMITS.palsPerIp, clientIp(c.request)],
    [LIMITS.lookedUpPerAccountDay, account.id, hashes.length],
    [LIMITS.lookedUpPerIpDay, clientIp(c.request), hashes.length],
  ]);
  if (hashes.length === 0) return json({ found: [] });
  const sent = new Map<string, string>();
  for (const hash of hashes) sent.set(await keep(c.env, hash), hash);
  const { results } = await c.env.DB.prepare(
    `SELECT f.hash, a.id, a.name, a.handle FROM findable_emails f JOIN accounts a ON a.id = f.account_id
     WHERE f.hash IN (${[...sent].map((_, i) => `?${i + 2}`).join(",")}) AND a.id <> ?1
       AND NOT EXISTS (SELECT 1 FROM blocks WHERE (account_id = ?1 AND blocked_id = a.id) OR (account_id = a.id AND blocked_id = ?1))`,
  ).bind(account.id, ...sent.keys()).all<{ hash: string; id: string; name: string; handle: string }>();
  return json({ found: results.map((row) => ({ ...row, hash: sent.get(row.hash) })) });
}

/** Pals of your pals who let pals find them, and aren't yours, asked, blocked or hidden. `via` is a pal you share. */
export const suggestionsFor = (db: D1Database, accountId: string): D1PreparedStatement =>
  db.prepare(
    `SELECT a.id, a.name, a.handle, MIN(v.name) AS via FROM pals mine
     JOIN pals theirs ON theirs.account_id = mine.pal_id
     JOIN accounts a ON a.id = theirs.pal_id AND a.findable = 1 AND a.id <> ?1
     JOIN accounts v ON v.id = mine.pal_id
     WHERE mine.account_id = ?1
       AND NOT EXISTS (SELECT 1 FROM pals WHERE account_id = ?1 AND pal_id = a.id)
       AND NOT EXISTS (SELECT 1 FROM requests WHERE (from_id = ?1 AND to_id = a.id) OR (from_id = a.id AND to_id = ?1))
       AND NOT EXISTS (SELECT 1 FROM blocks WHERE (account_id = ?1 AND blocked_id = a.id) OR (account_id = a.id AND blocked_id = ?1))
       AND NOT EXISTS (SELECT 1 FROM hidden WHERE account_id = ?1 AND hidden_id = a.id)
     GROUP BY a.id ORDER BY COUNT(*) DESC, a.name COLLATE NOCASE LIMIT 5`,
  ).bind(accountId);

export async function hideSuggestion(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  await c.env.DB.prepare("INSERT OR IGNORE INTO hidden (account_id, hidden_id) SELECT ?1, id FROM accounts WHERE id = ?2").bind(account.id, decodeURIComponent(c.params[0])).run();
  return json({ ok: true });
}
