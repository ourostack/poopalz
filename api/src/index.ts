import type { Env } from "./env";
import { newSecret } from "./account";
import { authenticate, later, me, type Ctx } from "./context";
import { assertKind, cleanHandle, suggestHandle } from "./handles";
import { deleteLog, getLog, putLog } from "./gutlog";
import { ApiError, errorResponse, json, nowIso, onlyKeys, randomFrom, readJson, sha256Hex } from "./http";
import { buildDropPush, buildPalPush, buildReactionPush, sendPush, type Device } from "./push";
import { LIMITS, clientIp, enforce } from "./ratelimit";
import { deleteSession, identityRows, openProof, postSignIn, postSignInEmail, revokeSignIns } from "./signin";
import { postDiagnostics, postEvents } from "./telemetry";
import { isPooType, normalizeEmoji } from "./types";

export type { Env };

const NAME_MAX = 24;
const INVITE_ALPHABET = "abcdefghjkmnpqrstuvwxyz23456789";

function cleanName(value: unknown): string {
  if (typeof value !== "string") throw new ApiError(400, "invalid_name", "name must be a string.");
  const name = value.normalize("NFC").replace(/\s+/g, " ").trim();
  const length = [...name].length;
  if (length < 1 || length > NAME_MAX) {
    throw new ApiError(400, "invalid_name", `name must be 1 to ${NAME_MAX} characters.`);
  }
  assertKind(name, "invalid_name");
  return name;
}

function handleBase(name: string): string {
  const slug = name
    .normalize("NFKD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "")
    .slice(0, 12);
  return slug || "pal";
}

function isUniqueViolation(err: unknown): boolean {
  return String((err as Error)?.message ?? err).includes("UNIQUE constraint failed");
}

const handleTaken = (err: unknown) => String((err as Error)?.message ?? err).includes("accounts.handle");
const takenError = (handle: string) => new ApiError(409, "handle_taken", `@${handle} is taken.`);

async function areMutualPals(db: D1Database, a: string, b: string): Promise<boolean> {
  const row = await db.prepare("SELECT 1 AS ok FROM pals WHERE account_id = ?1 AND pal_id = ?2").bind(a, b).first();
  return Boolean(row);
}

async function devicesFor(db: D1Database, accountIds: string[]): Promise<Device[]> {
  if (accountIds.length === 0) return [];
  const placeholders = accountIds.map((_, i) => `?${i + 1}`).join(",");
  const { results } = await db
    .prepare(`SELECT apns_token AS token, environment FROM devices WHERE account_id IN (${placeholders})`)
    .bind(...accountIds)
    .all<Device>();
  return results;
}

// ---------- handlers ----------

async function createAccount(c: Ctx): Promise<Response> {
  const body = await readJson(c.request);
  const name = cleanName(body.name);
  const chosen = body.handle === undefined ? undefined : cleanHandle(body.handle);
  await enforce(c.env.DB, [[LIMITS.accountsPerIp, clientIp(c.request)]]);
  // Without a proof this makes an anonymous account, which only builds from before sign-in still ask for.
  const proof = body.proof === undefined ? null : await openProof(c.env.DB, body.proof);

  const token = newSecret();
  const tokenHash = await sha256Hex(token);
  const id = crypto.randomUUID();
  const base = handleBase(name);
  for (let attempt = 0; attempt < 8; attempt++) {
    const handle = chosen ?? `${base}-${randomFrom(INVITE_ALPHABET, attempt < 4 ? 3 : 5)}`;
    const inviteCode = randomFrom(INVITE_ALPHABET, 8);
    try {
      await c.env.DB.batch([
        c.env.DB.prepare(
          `INSERT INTO accounts (id, token_hash, name, handle, invite_code, poo_count, created_at)
           VALUES (?1, ?2, ?3, ?4, ?5, 0, ?6)`,
        ).bind(id, tokenHash, name, handle, inviteCode, nowIso()),
        ...(proof ? identityRows(c.env.DB, proof, id) : []),
      ]);
      return json({ id, token, name, handle, inviteCode, signIns: proof ? [proof.kind] : [] }, 201);
    } catch (err) {
      if (chosen && handleTaken(err)) throw takenError(chosen);
      if (String(err).includes("identities.")) throw new ApiError(409, "identity_taken", "You already have an account. Sign in again to open it.");
      if (!isUniqueViolation(err)) throw err;
    }
  }
  throw new ApiError(503, "handle_exhausted", "Could not pick a unique handle. Try again.");
}

async function getMe(c: Ctx): Promise<Response> {
  return json(await me(c, await authenticate(c)));
}

async function patchMe(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const body = await readJson(c.request);
  onlyKeys(body, ["name", "handle"]);
  if (body.name !== undefined) account.name = cleanName(body.name);
  // Sending back the handle you already have is always fine, whatever today's rules say.
  if (body.handle !== undefined && body.handle !== account.handle) {
    account.handle = cleanHandle(body.handle);
    await enforce(c.env.DB, [[LIMITS.handleChangesPerAccount, account.id]]);
  }
  try {
    await c.env.DB.prepare("UPDATE accounts SET name = ?1, handle = ?2 WHERE id = ?3").bind(account.name, account.handle, account.id).run();
  } catch (err) {
    throw handleTaken(err) ? takenError(account.handle) : err;
  }
  return json(await me(c, account));
}

/** Is a handle free? No sign-in needed, so it works while signing up; an invalid one is an answer, not an error. */
async function checkHandle(c: Ctx): Promise<Response> {
  await enforce(c.env.DB, [[LIMITS.handleChecksPerIp, clientIp(c.request)]]);
  let handle: string;
  try {
    handle = cleanHandle(decodeURIComponent(c.params[0]));
  } catch (err) {
    if (!(err instanceof ApiError)) throw err;
    return json({ available: false, reason: err.message });
  }
  const taken = await c.env.DB.prepare("SELECT 1 AS ok FROM accounts WHERE handle = ?1").bind(handle).first();
  if (!taken) return json({ handle, available: true });
  return json({ handle, available: false, reason: takenError(handle).message, suggestion: await suggestHandle(c.env.DB, handle) });
}

/** Who an invite is from, so the app can say so before you accept. Only someone holding the code can ask. */
async function getInvite(c: Ctx): Promise<Response> {
  await enforce(c.env.DB, [[LIMITS.palsPerIp, clientIp(c.request)]]);
  const from = await c.env.DB.prepare("SELECT name, handle FROM accounts WHERE invite_code = ?1")
    .bind(decodeURIComponent(c.params[0]).toLowerCase())
    .first<{ name: string; handle: string }>();
  if (!from) throw new ApiError(404, "invite_not_found", "No pal has that invite code.");
  return json({ from });
}

async function deleteMe(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const db = c.env.DB;
  await revokeSignIns(c, account.id);
  // Foreign keys cascade too; the explicit deletes make it independent of PRAGMA state.
  await db.batch([
    db.prepare("DELETE FROM reactions WHERE from_id = ?1 OR drop_id IN (SELECT id FROM drops WHERE from_id = ?1)").bind(account.id),
    db.prepare("DELETE FROM drop_recipients WHERE to_id = ?1 OR drop_id IN (SELECT id FROM drops WHERE from_id = ?1)").bind(account.id),
    db.prepare("DELETE FROM drops WHERE from_id = ?1").bind(account.id),
    db.prepare("DELETE FROM pals WHERE account_id = ?1 OR pal_id = ?1").bind(account.id),
    db.prepare("DELETE FROM blocks WHERE account_id = ?1 OR blocked_id = ?1").bind(account.id),
    db.prepare("DELETE FROM devices WHERE account_id = ?1").bind(account.id),
    db.prepare("DELETE FROM gut_logs WHERE account_id = ?1").bind(account.id),
    db.prepare("DELETE FROM sessions WHERE account_id = ?1").bind(account.id),
    db.prepare("DELETE FROM proofs WHERE subject IN (SELECT subject FROM identities WHERE account_id = ?1)").bind(account.id),
    db.prepare("DELETE FROM identities WHERE account_id = ?1").bind(account.id),
    db.prepare("DELETE FROM accounts WHERE id = ?1").bind(account.id),
  ]);
  return json({ ok: true, deleted: true });
}

const APNS_TOKEN = /^[0-9a-fA-F]{32,200}$/;
/** A registration token, or the 22-character installation ID that Firebase is moving to. */
const FCM_TOKEN = /^[A-Za-z0-9_:-]{20,1024}$/;

async function putDevice(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const body = await readJson(c.request);
  onlyKeys(body, ["apnsToken", "environment", "fcmToken"]);
  const android = body.fcmToken !== undefined;
  const token = String((android ? body.fcmToken : body.apnsToken) ?? "").trim();
  if (!(android ? FCM_TOKEN : APNS_TOKEN).test(token)) {
    throw new ApiError(400, "invalid_push_token", "Send apnsToken, a hex APNs device token, or fcmToken, an FCM registration token.");
  }
  const environment = android ? "fcm" : (body.environment ?? "production");
  if (!android && environment !== "sandbox" && environment !== "production") {
    throw new ApiError(400, "invalid_environment", 'environment must be "sandbox" or "production".');
  }
  // A token belongs to one install; if it moved accounts, it moves with it.
  await c.env.DB.prepare(
    `INSERT INTO devices (apns_token, account_id, environment, updated_at) VALUES (?1, ?2, ?3, ?4)
     ON CONFLICT(apns_token) DO UPDATE SET account_id = excluded.account_id,
       environment = excluded.environment, updated_at = excluded.updated_at`,
  )
    .bind(android ? token : token.toLowerCase(), account.id, environment, nowIso())
    .run();
  return json({ ok: true }, 201);
}

async function deleteDevice(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const token = decodeURIComponent(c.params[0]);
  await c.env.DB.prepare("DELETE FROM devices WHERE apns_token IN (?1, lower(?1)) AND account_id = ?2").bind(token, account.id).run();
  return json({ ok: true });
}

async function addPal(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const body = await readJson(c.request);
  const code = typeof body.inviteCode === "string" ? body.inviteCode.trim().toLowerCase() : "";
  if (!code) throw new ApiError(400, "invalid_invite_code", "inviteCode is required.");
  await enforce(c.env.DB, [
    [LIMITS.palsPerAccount, account.id],
    [LIMITS.palsPerIp, clientIp(c.request)],
  ]);
  const pal = await c.env.DB.prepare("SELECT id, name, handle FROM accounts WHERE invite_code = ?1")
    .bind(code)
    .first<{ id: string; name: string; handle: string }>();
  if (!pal) throw new ApiError(404, "invite_not_found", "No pal has that invite code.");
  if (pal.id === account.id) throw new ApiError(400, "cannot_pal_self", "You can't be your own pal (we checked).");
  const at = nowIso();
  const db = c.env.DB;
  // A blocked pair reads as an unknown code, so nobody learns they were blocked.
  const blocked = await db
    .prepare("SELECT 1 AS ok FROM blocks WHERE (account_id = ?1 AND blocked_id = ?2) OR (account_id = ?2 AND blocked_id = ?1)")
    .bind(account.id, pal.id)
    .first();
  if (blocked) throw new ApiError(404, "invite_not_found", "No pal has that invite code.");
  const [first] = await db.batch([
    db.prepare("INSERT OR IGNORE INTO pals (account_id, pal_id, created_at) VALUES (?1, ?2, ?3)").bind(account.id, pal.id, at),
    db.prepare("INSERT OR IGNORE INTO pals (account_id, pal_id, created_at) VALUES (?1, ?2, ?3)").bind(pal.id, account.id, at),
  ]);
  const created = (first.meta.changes ?? 0) > 0;
  if (created) {
    later(c, async () => sendPush(c.env, await devicesFor(db, [pal.id]), buildPalPush(account.name)));
  }
  return json({ pal: { ...pal, since: at }, created }, 201);
}

async function listPals(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const { results } = await c.env.DB.prepare(
    `SELECT a.id, a.name, a.handle, p.created_at AS since FROM pals p JOIN accounts a ON a.id = p.pal_id
     WHERE p.account_id = ?1 ORDER BY a.name COLLATE NOCASE, a.handle`,
  )
    .bind(account.id)
    .all<{ id: string; name: string; handle: string; since: string }>();
  return json({ pals: results });
}

/** Ends it both ways: no longer pals, and gone from each other's feeds. */
const partWays = (db: D1Database, a: string, b: string): D1PreparedStatement[] => [
  db.prepare("DELETE FROM pals WHERE (account_id = ?1 AND pal_id = ?2) OR (account_id = ?2 AND pal_id = ?1)").bind(a, b),
  db.prepare(
    `DELETE FROM drop_recipients WHERE (to_id = ?1 AND drop_id IN (SELECT id FROM drops WHERE from_id = ?2))
       OR (to_id = ?2 AND drop_id IN (SELECT id FROM drops WHERE from_id = ?1))`,
  ).bind(a, b),
];

async function removePal(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const palId = decodeURIComponent(c.params[0]);
  await c.env.DB.batch(partWays(c.env.DB, account.id, palId));
  return json({ ok: true });
}

/** Blocks someone: you stop being pals and can't be again. `report: true` also flags them for us to look at. */
async function blockAccount(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const body = await readJson(c.request);
  onlyKeys(body, ["id", "report"]);
  const db = c.env.DB;
  if (typeof body.id !== "string" || body.id === account.id || !(await areMutualPals(db, account.id, body.id))) {
    throw new ApiError(400, "not_a_pal", "You can only block a pal.");
  }
  const at = nowIso();
  await db.batch([
    db.prepare("INSERT OR REPLACE INTO blocks (account_id, blocked_id, created_at, reported_at) VALUES (?1, ?2, ?3, ?4)")
      .bind(account.id, body.id, at, body.report === true ? at : null),
    ...partWays(db, account.id, body.id),
  ]);
  const { EMAIL, EMAIL_FROM, REPORTS_TO } = c.env;
  if (body.report === true && EMAIL && EMAIL_FROM && REPORTS_TO) {
    later(c, () => EMAIL.send({
      from: { email: EMAIL_FROM, name: "Poopalz" }, to: REPORTS_TO, subject: "A pal was reported",
      text: `Account ${account.id} reported account ${body.id} at ${at}. Look at their name and handle within a day.`,
    }));
  }
  return json({ ok: true }, 201);
}

/** How old a queued drop's client time may be. Older ones are refused: a day-old "I'm pooping" helps nobody. */
const MAX_DROP_AGE_MS = 24 * 60 * 60 * 1000;
const CLIENT_ID = /^[A-Za-z0-9_-]{8,64}$/;

async function existingDrop(db: D1Database, accountId: string, clientId: string): Promise<Response | null> {
  const row = await db
    .prepare(
      `SELECT d.id, d.type, d.at, (SELECT COUNT(*) FROM drop_recipients r WHERE r.drop_id = d.id) AS recipient_count
       FROM drops d WHERE d.from_id = ?1 AND d.client_id = ?2`,
    )
    .bind(accountId, clientId)
    .first<{ id: string; type: string; at: string; recipient_count: number }>();
  if (!row) return null;
  return json({ drop: { id: row.id, type: row.type, at: row.at, recipientCount: row.recipient_count }, duplicate: true }, 200);
}

async function createDrop(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const body = await readJson(c.request);
  // Only the type is ever shared. Anything else (Bristol type, colour, notes...) is refused outright.
  // clientId and at are the app outbox's idempotency key and the time the drop happened.
  onlyKeys(body, ["type", "to", "clientId", "at"]);
  if (!isPooType(body.type)) throw new ApiError(400, "invalid_type", "type must be one of the 13 poo types.");
  const type = body.type;
  const db = c.env.DB;

  let clientId: string | null = null;
  if (body.clientId !== undefined) {
    if (typeof body.clientId !== "string" || !CLIENT_ID.test(body.clientId)) {
      throw new ApiError(400, "invalid_client_id", "clientId must be 8 to 64 letters, digits, - or _.");
    }
    clientId = body.clientId;
    // A retry of a drop we already have: answer with the original, send nothing again.
    const again = await existingDrop(db, account.id, clientId);
    if (again) return again;
  }

  let at = nowIso();
  if (body.at !== undefined) {
    const when = typeof body.at === "string" ? Date.parse(body.at) : NaN;
    if (Number.isNaN(when)) throw new ApiError(400, "invalid_at", "at must be an ISO 8601 time.");
    const now = Date.now();
    if (when < now - MAX_DROP_AGE_MS) throw new ApiError(400, "stale_drop", "That drop is more than a day old.");
    // A clock a little ahead is clamped to now.
    at = new Date(Math.min(when, now)).toISOString();
  }

  const { results: palRows } = await db.prepare("SELECT pal_id FROM pals WHERE account_id = ?1").bind(account.id).all<{ pal_id: string }>();
  const palIds = new Set(palRows.map((r) => r.pal_id));
  let recipients: string[];
  if (body.to === "all") {
    recipients = [...palIds];
  } else if (Array.isArray(body.to) && body.to.length > 0 && body.to.every((x) => typeof x === "string")) {
    recipients = [...new Set(body.to as string[])];
    const notPal = recipients.find((id) => !palIds.has(id));
    if (notPal) throw new ApiError(400, "not_a_pal", "You can only drop on your pals.");
  } else {
    throw new ApiError(400, "invalid_to", 'to must be "all" or a non-empty array of pal ids.');
  }

  await enforce(db, [
    [LIMITS.dropsPerAccount, account.id],
    [LIMITS.dropsPerIp, clientIp(c.request)],
  ]);

  const id = crypto.randomUUID();
  try {
    await db.batch([
      db.prepare("INSERT INTO drops (id, from_id, type, at, client_id) VALUES (?1, ?2, ?3, ?4, ?5)").bind(id, account.id, type, at, clientId),
      ...recipients.map((to) => db.prepare("INSERT INTO drop_recipients (drop_id, to_id) VALUES (?1, ?2)").bind(id, to)),
      db.prepare("UPDATE accounts SET poo_count = poo_count + 1 WHERE id = ?1").bind(account.id),
    ]);
  } catch (err) {
    // Two retries raced: the unique index let one in; answer the other with it.
    if (clientId) {
      const again = await existingDrop(db, account.id, clientId);
      if (again) return again;
    }
    throw err;
  }

  later(c, async () => sendPush(c.env, await devicesFor(db, recipients), buildDropPush(account.name, type, id)));
  return json({ drop: { id, type, at, recipientCount: recipients.length } }, 201);
}

interface FeedRow {
  id: string;
  type: string;
  at: string;
  from_id: string;
  from_name: string;
  from_handle: string;
}

async function feed(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const db = c.env.DB;
  const before = c.url.searchParams.get("before");
  if (before && Number.isNaN(Date.parse(before))) throw new ApiError(400, "invalid_before", "before must be an ISO 8601 time.");
  const beforeIso = before ? new Date(before).toISOString() : "9999-12-31T23:59:59.999Z";
  const rawLimit = Number(c.url.searchParams.get("limit") ?? 50);
  const limit = Number.isFinite(rawLimit) ? Math.min(90, Math.max(1, Math.floor(rawLimit))) : 50;

  const { results: rows } = await db
    .prepare(
      `SELECT d.id, d.type, d.at, a.id AS from_id, a.name AS from_name, a.handle AS from_handle
       FROM drops d JOIN accounts a ON a.id = d.from_id
       WHERE d.at < ?2 AND (d.from_id = ?1 OR d.id IN (SELECT drop_id FROM drop_recipients WHERE to_id = ?1))
       ORDER BY d.at DESC, d.id DESC
       LIMIT ?3`,
    )
    .bind(account.id, beforeIso, limit)
    .all<FeedRow>();

  const reactionsByDrop = new Map<string, Array<{ from: { id: string; name: string }; emoji: string; at: string }>>();
  if (rows.length > 0) {
    const ids = rows.map((r) => r.id);
    const placeholders = ids.map((_, i) => `?${i + 2}`).join(",");
    // Show a reaction to me if I sent the drop, I reacted, or the reactor is the dropper or my pal.
    const { results } = await db
      .prepare(
        `SELECT r.drop_id, r.emoji, r.at, a.id AS from_id, a.name AS from_name, d.from_id AS dropper
         FROM reactions r JOIN accounts a ON a.id = r.from_id JOIN drops d ON d.id = r.drop_id
         WHERE r.drop_id IN (${placeholders})
           AND (d.from_id = ?1 OR r.from_id = ?1 OR r.from_id = d.from_id
                OR r.from_id IN (SELECT pal_id FROM pals WHERE account_id = ?1))
         ORDER BY r.at ASC`,
      )
      .bind(account.id, ...ids)
      .all<{ drop_id: string; emoji: string; at: string; from_id: string; from_name: string }>();
    for (const r of results) {
      const list = reactionsByDrop.get(r.drop_id) ?? [];
      list.push({ from: { id: r.from_id, name: r.from_name }, emoji: r.emoji, at: r.at });
      reactionsByDrop.set(r.drop_id, list);
    }
  }

  const items = rows.map((r) => ({
    id: r.id,
    from: { id: r.from_id, name: r.from_name, handle: r.from_handle },
    type: r.type,
    at: r.at,
    mine: r.from_id === account.id,
    reactions: reactionsByDrop.get(r.id) ?? [],
  }));
  const nextBefore = rows.length === limit ? rows[rows.length - 1].at : null;
  return json({ items, nextBefore });
}

async function canSeeDrop(db: D1Database, dropId: string, accountId: string): Promise<{ from_id: string } | null> {
  return db
    .prepare(
      `SELECT d.from_id FROM drops d WHERE d.id = ?1
       AND (d.from_id = ?2 OR EXISTS (SELECT 1 FROM drop_recipients WHERE drop_id = ?1 AND to_id = ?2))`,
    )
    .bind(dropId, accountId)
    .first<{ from_id: string }>();
}

async function react(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const dropId = decodeURIComponent(c.params[0]);
  const body = await readJson(c.request);
  const emoji = normalizeEmoji(body.emoji);
  if (!emoji) throw new ApiError(400, "invalid_emoji", "emoji must be one of 🙌 👏 😂 🤢 🫡 🔥 💪 🧻.");
  const db = c.env.DB;
  const drop = await canSeeDrop(db, dropId, account.id);
  if (!drop) throw new ApiError(404, "drop_not_found", "No such drop.");
  await enforce(db, [
    [LIMITS.reactionsPerAccount, account.id],
    [LIMITS.reactionsPerIp, clientIp(c.request)],
  ]);
  const at = nowIso();
  await db
    .prepare(
      `INSERT INTO reactions (drop_id, from_id, emoji, at) VALUES (?1, ?2, ?3, ?4)
       ON CONFLICT(drop_id, from_id) DO UPDATE SET emoji = excluded.emoji, at = excluded.at`,
    )
    .bind(dropId, account.id, emoji, at)
    .run();
  if (drop.from_id !== account.id) {
    later(c, async () => sendPush(c.env, await devicesFor(db, [drop.from_id]), buildReactionPush(account.name, emoji, dropId)));
  }
  return json({ reaction: { dropId, from: { id: account.id, name: account.name }, emoji, at } }, 201);
}

async function unreact(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const dropId = decodeURIComponent(c.params[0]);
  await c.env.DB.prepare("DELETE FROM reactions WHERE drop_id = ?1 AND from_id = ?2").bind(dropId, account.id).run();
  return json({ ok: true });
}

// ---------- router ----------

type Handler = (c: Ctx) => Promise<Response>;
const routes: Array<[string, RegExp, Handler]> = [
  ["GET", /^\/health$/, async () => json({ ok: true })],
  ["POST", /^\/v1\/accounts$/, createAccount],
  ["POST", /^\/v1\/signin$/, postSignIn],
  ["POST", /^\/v1\/signin\/email$/, postSignInEmail],
  ["DELETE", /^\/v1\/session$/, deleteSession],
  ["POST", /^\/v1\/events$/, postEvents],
  ["POST", /^\/v1\/diagnostics$/, postDiagnostics],
  ["GET", /^\/v1\/handles\/([^/]+)$/, checkHandle],
  ["GET", /^\/v1\/invites\/([^/]+)$/, getInvite],
  ["GET", /^\/v1\/me$/, getMe],
  ["PATCH", /^\/v1\/me$/, patchMe],
  ["DELETE", /^\/v1\/me$/, deleteMe],
  ["GET", /^\/v1\/log$/, getLog],
  ["PUT", /^\/v1\/log$/, putLog],
  ["DELETE", /^\/v1\/log$/, deleteLog],
  ["POST", /^\/v1\/devices$/, putDevice],
  ["DELETE", /^\/v1\/devices\/([^/]+)$/, deleteDevice],
  ["POST", /^\/v1\/pals$/, addPal],
  ["GET", /^\/v1\/pals$/, listPals],
  ["DELETE", /^\/v1\/pals\/([^/]+)$/, removePal],
  ["POST", /^\/v1\/blocks$/, blockAccount],
  ["POST", /^\/v1\/drops$/, createDrop],
  ["GET", /^\/v1\/feed$/, feed],
  ["POST", /^\/v1\/drops\/([^/]+)\/reactions$/, react],
  ["DELETE", /^\/v1\/drops\/([^/]+)\/reactions$/, unreact],
];

export default {
  /** Clears out what has expired: sign-in proofs, and rate-limit counts with their IP addresses. */
  async scheduled(_event: ScheduledController, env: Env): Promise<void> {
    await env.DB.batch([
      env.DB.prepare("DELETE FROM proofs WHERE expires_at < ?1").bind(nowIso()),
      env.DB.prepare("DELETE FROM rate_limits WHERE expires_at < ?1").bind(Math.floor(Date.now() / 1000)),
    ]);
  },

  async fetch(request: Request, env: Env, exec: ExecutionContext): Promise<Response> {
    const url = new URL(request.url);
    try {
      let pathMatched = false;
      for (const [method, pattern, handler] of routes) {
        const m = pattern.exec(url.pathname);
        if (!m) continue;
        pathMatched = true;
        if (method !== request.method) continue;
        return await handler({ request, env, exec, url, params: m.slice(1) });
      }
      if (pathMatched) throw new ApiError(405, "method_not_allowed", `${request.method} is not allowed here.`);
      throw new ApiError(404, "not_found", "Nothing here but us pals.");
    } catch (err) {
      if (err instanceof ApiError) return errorResponse(err);
      console.error("unhandled", err);
      return errorResponse(new ApiError(500, "internal", "Something went wrong. It's not you, it's us."));
    }
  },
} satisfies ExportedHandler<Env>;
