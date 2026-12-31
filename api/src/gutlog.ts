/** Keeps each person's gut log as an encrypted blob. The key never comes here; LOG-FORMAT.md says what both apps put inside. */
import { authenticate, type Ctx } from "./context";
import { ApiError, json, nowIso, onlyKeys, readJson } from "./http";
import { LIMITS, clientIp, enforce } from "./ratelimit";

/** Base64url characters, so 768 KB. D1 takes no row over 2 MB. */
export const BLOB_MAX = 1024 * 1024;
const BLOB = /^[A-Za-z0-9_-]{40,}$/;
const KEY_ID = /^[0-9a-f]{16}$/;

const conflict = () => new ApiError(409, "log_conflict", "Another phone saved this log first. Read it again.");
const tooBig = () => new ApiError(413, "log_too_big", "Your log is too big to back up.");

export async function getLog(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const log = await c.env.DB.prepare("SELECT version, key_id AS keyId, blob, updated_at AS updatedAt FROM gut_logs WHERE account_id = ?1").bind(account.id).first();
  return json({ log });
}

/**
 * Replaces the log only when the phone has seen the newest version and holds the same key. `startOver` takes a new key, for
 * someone who agreed to lose that version. It's one write, so no other phone finds the backup gone and stops its own.
 */
export async function putLog(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  await enforce(c.env.DB, [
    [LIMITS.logWritesPerAccount, account.id],
    [LIMITS.logWritesPerIp, clientIp(c.request)],
  ]);
  if (Number(c.request.headers.get("content-length") ?? 0) > BLOB_MAX + 1024) throw tooBig();
  const body = await readJson(c.request);
  onlyKeys(body, ["baseVersion", "keyId", "blob", "startOver"]);
  const { baseVersion, keyId, blob, startOver } = body;
  // An account from before sign-in disappears when its owner signs in to another, and its log would go with it.
  const signedIn = await c.env.DB.prepare("SELECT 1 AS ok FROM identities WHERE account_id = ?1").bind(account.id).first();
  if (!signedIn) throw new ApiError(403, "sign_in_first", "Sign in to back up your log.");
  if (typeof baseVersion !== "number" || !Number.isSafeInteger(baseVersion) || baseVersion < 0) {
    throw new ApiError(400, "invalid_base_version", "baseVersion must be the version last read, or 0 for none.");
  }
  if (startOver !== undefined && (startOver !== true || baseVersion === 0)) {
    throw new ApiError(400, "invalid_start_over", "startOver must be true, with the version to replace as baseVersion.");
  }
  if (typeof keyId !== "string" || !KEY_ID.test(keyId)) throw new ApiError(400, "invalid_key_id", "keyId must be 16 hex characters.");
  if (typeof blob === "string" && blob.length > BLOB_MAX) throw tooBig();
  if (typeof blob !== "string" || !BLOB.test(blob)) throw new ApiError(400, "invalid_blob", "blob must be base64url.");

  const at = nowIso();
  const db = c.env.DB;
  // A first version is the time, so a log that was deleted and started again never reuses an old version.
  const write = baseVersion === 0
    ? db.prepare("INSERT OR IGNORE INTO gut_logs (account_id, version, key_id, blob, updated_at) VALUES (?1, ?2, ?3, ?4, ?5) RETURNING version")
        .bind(account.id, Date.now(), keyId, blob, at)
    : db.prepare(`UPDATE gut_logs SET version = version + 1, key_id = ?3, blob = ?4, updated_at = ?5 WHERE account_id = ?1 AND version = ?2 ${startOver ? "" : "AND key_id = ?3"} RETURNING version`)
        .bind(account.id, baseVersion, keyId, blob, at);
  const saved = await write.first<{ version: number }>();
  if (!saved) throw conflict();
  return json({ version: saved.version, updatedAt: at });
}

/** Deletes the version the person agreed to lose, never one saved since. Deleting nothing is fine, so a retry is too. */
export async function deleteLog(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const db = c.env.DB;
  await db.prepare("DELETE FROM gut_logs WHERE account_id = ?1 AND version = ?2").bind(account.id, Number(c.url.searchParams.get("version"))).run();
  if (await db.prepare("SELECT 1 AS ok FROM gut_logs WHERE account_id = ?1").bind(account.id).first()) throw conflict();
  return json({ ok: true });
}
