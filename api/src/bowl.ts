/** The inner bowl: private details of a drop, locked on one phone for the pals its owner picked. Nothing here can open them. */
import { authenticate, later, notify, type Ctx } from "./context";
import { ApiError, json, nowIso, onlyKeys, readJson } from "./http";
import { buildDetailsPush } from "./push";
import { LIMITS, clientIp, enforce } from "./ratelimit";
import { addOne } from "./telemetry";

/** 32 bytes, base64url. */
const KEY = /^[A-Za-z0-9_-]{43}$/;
const KEY_ID = /^[0-9a-f]{16}$/;
const BLOB = /^[A-Za-z0-9_-]{40,4096}$/;
const DETAILS_MAX = 256 * 1024;
/** One a phone, unless iCloud Keychain has carried the first one along. */
const KEYS_EACH = 5;

/** Your keys, and those of your pals. */
export async function getBowl(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const { results } = await c.env.DB
    .prepare("SELECT account_id AS id, key FROM bowl_keys WHERE account_id = ?1 OR account_id IN (SELECT pal_id FROM pals WHERE account_id = ?1) ORDER BY at")
    .bind(account.id)
    .all<{ id: string; key: string }>();
  const pals: Record<string, string[]> = {};
  for (const { id, key } of results) (pals[id] ??= []).push(key);
  const { [account.id]: mine = [], ...rest } = pals;
  return json({ mine, pals: rest });
}

export async function putBowlKey(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const db = c.env.DB;
  await enforce(db, [
    [LIMITS.bowlKeysPerAccount, account.id],
    [LIMITS.logWritesPerIp, clientIp(c.request)],
  ]);
  const body = await readJson(c.request);
  onlyKeys(body, ["key"]);
  if (typeof body.key !== "string" || !KEY.test(body.key)) throw new ApiError(400, "invalid_key", "key must be 32 bytes, base64url.");
  await db.batch([
    db.prepare("INSERT OR IGNORE INTO bowl_keys (account_id, key, at) VALUES (?1, ?2, ?3)").bind(account.id, body.key, nowIso()),
    db.prepare("DELETE FROM bowl_keys WHERE account_id = ?1 AND key NOT IN (SELECT key FROM bowl_keys WHERE account_id = ?1 ORDER BY at DESC, rowid DESC LIMIT ?2)").bind(account.id, KEYS_EACH),
  ]);
  return json({ ok: true });
}

/** Who can see how a drop of yours went: exactly the pals in `to`, of those who were told about it. Each hears once that you did, never what. */
export async function putDetails(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const db = c.env.DB;
  const drop = decodeURIComponent(c.params[0]);
  await enforce(db, [
    [LIMITS.logWritesPerAccount, account.id],
    [LIMITS.logWritesPerIp, clientIp(c.request)],
  ]);
  if (!(Number(c.request.headers.get("content-length") ?? 0) <= DETAILS_MAX)) throw new ApiError(413, "details_too_big", "That's too many details.");
  const body = await readJson(c.request);
  onlyKeys(body, ["to"]);
  const isLocked = (one: unknown) =>
    one !== null && typeof one === "object" && !Array.isArray(one) &&
    Object.entries(one).length <= KEYS_EACH && Object.entries(one).every(([id, blob]) => KEY_ID.test(id) && typeof blob === "string" && BLOB.test(blob));
  if (body.to === null || typeof body.to !== "object" || Array.isArray(body.to) || !Object.values(body.to).every(isLocked)) {
    throw new ApiError(400, "invalid_details", "to must hold each pal's id with a blob for each of their keys.");
  }
  const mine = await db.prepare("SELECT EXISTS (SELECT 1 FROM drop_recipients WHERE drop_id = d.id AND details IS NOT NULL) AS shown FROM drops d WHERE d.id = ?1 AND d.from_id = ?2")
    .bind(drop, account.id).first<{ shown: number }>();
  if (!mine) throw new ApiError(404, "drop_not_found", "No such drop.");
  const [now, , told] = await db.batch<{ id: string; shown: number }>([
    db.prepare("UPDATE drop_recipients SET details = (SELECT value FROM json_each(?2) WHERE key = to_id) WHERE drop_id = ?1 RETURNING to_id AS id, details IS NOT NULL AS shown").bind(drop, JSON.stringify(body.to)),
    // Taken back before their phone could hear, so they can still hear another time.
    db.prepare(
      `UPDATE drop_recipients SET details_told = 0 WHERE drop_id = ?2 AND details IS NULL AND to_id IN
         (SELECT account_id FROM missed WHERE from_id = ?1 AND kind = 'details' AND json_extract(payload, '$.dropId') = ?2)`,
    ).bind(account.id, drop),
    db.prepare("UPDATE drop_recipients SET details_told = 1 WHERE drop_id = ?1 AND details IS NOT NULL AND details_told = 0 RETURNING to_id AS id, 1 AS shown").bind(drop),
    // `Unsent` may have this ping too. If they're shown again, that's another one.
    db.prepare(
      `INSERT OR IGNORE INTO taken (account_id, ping, go, at) SELECT account_id, ping, 'taken back', ?3 FROM missed
         WHERE from_id = ?1 AND kind = 'details' AND json_extract(payload, '$.dropId') = ?2 AND ping IS NOT NULL
         AND account_id NOT IN (SELECT to_id FROM drop_recipients WHERE drop_id = ?2 AND details IS NOT NULL)`,
    ).bind(account.id, drop, nowIso()),
    db.prepare(
      `DELETE FROM missed WHERE from_id = ?1 AND kind = 'details' AND json_extract(payload, '$.dropId') = ?2
         AND account_id NOT IN (SELECT to_id FROM drop_recipients WHERE drop_id = ?2 AND details IS NOT NULL)`,
    ).bind(account.id, drop),
  ]);
  const shown = now.results.filter((one) => one.shown).map((one) => one.id);
  if (!mine.shown && shown.length > 0) later(c, () => addOne(db, "shown_details"));
  const news = told.results.map((one) => one.id);
  if (news.length > 0) notify(c, news, account.id, "details", (line) => buildDetailsPush(account.name, drop, line));
  return json({ shown });
}
