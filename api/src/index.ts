import { WorkerEntrypoint } from "cloudflare:workers";
import { alreadyHasAccount, clearExpired, identityRows, newSecret, postChallenge, postKey, proven, sendShared, signUpProof } from "app-services";
import PostalMime from "postal-mime";
import type { Env } from "./env";
import { getBowl, putBowlKey, putDetails } from "./bowl";
import { authenticate, forgetOld, later, me, notify, sendMissed, type Account, type Ctx } from "./context";
import { claimInvites, findPals, hideSuggestion, setFindable } from "./findpals";
import { assertKind, cleanHandle, suggestHandle, cleanWords } from "./handles";
import { deleteLog, getLog, putLog } from "./gutlog";
import { deleteIdeas, ideasAddress, ideasGo, ideasIds, ideasNews } from "./ideas";
import { ApiError, INVITE_ALPHABET, errorResponse, json, nowIso, onlyKeys, randomFrom, readJson, sha256Hex } from "./http";
import { acceptRequest, addPal, areMutualPals, askPal, blockAccount, cancelInvite, createInvite, declineRequest, getInvite, inviteOpened, inviteSent, listPals, newInviteCode, patchPal, removePal } from "./pals";
import { PICTURE_EMOJI, getPicture, isTheirPicture, postPicture } from "./pictures";
import { again, buildCompanyPush, buildDropPush, buildLatePush, buildReactionPush, named, ourLine, type Device, type Says } from "./push";
import { LIMITS, clientIp, enforce } from "./ratelimit";
import { addressOf, deleteSession, postSignIn, postSignInCode, postSignInEmail, revokeSignIns, signInWith } from "./signin";
import { answered, dayOf, rise } from "./streaks";
import { addOne, postDiagnostics, postEvents } from "./telemetry";
import { readKeys } from "./lock";
import { LONGEST_MS, WAITS_FOR_MS, comeBack, company, deleting, goIn, goToo, leave, reacted, visit, open, type MyDrop } from "./loo";
import { Room, type Seated, type Waiting } from "./room";
import { KINDS, POO_TYPES, REACTION_EMOJI, isPooType, normalizeEmoji, readable, type PooType } from "./types";
import { Unsent } from "./unsent";
import { openToWebApp } from "./web";
import { readEndpoint } from "./webpush";

export type { Env };
export { Room, Unsent };

/** What poopalz.com calls. A Worker of ours reaches it by a binding, and nobody else can. */
export class Invites extends WorkerEntrypoint<Env> {
  opened(code: string): Promise<void> {
    return inviteOpened({ env: this.env, exec: this.ctx }, code);
  }
}

const NAME_MAX = 24;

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
const hasAccount = async (db: D1Database, { kind, subject }: Awaited<ReturnType<typeof signUpProof>>) =>
  (await db.prepare("SELECT 1 FROM identities WHERE kind = ?1 AND subject = ?2").bind(kind, subject).first()) !== null;

// ---------- handlers ----------

async function createAccount(c: Ctx): Promise<Response> {
  const body = await readJson(c.request);
  // Only builds from before sign-in (12 and older) leave it out. They don't show this answer, so they're expired on TestFlight.
  // Checked before anything is written.
  if (body.proof === undefined || body.proof === null) throw new ApiError(403, "update_app", "Update Poopalz to make an account. You sign in first now.");
  const name = cleanName(body.name);
  const chosen = body.handle === undefined ? undefined : cleanHandle(body.handle);
  // After the name, so one we refuse doesn't use up the network's accounts.
  const proof = await signUpProof(signInWith(c), c.request, body.proof);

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
        ...identityRows(c.env.DB, proof, id),
      ]);
      await claimInvites(c, { id, name }, addressOf(proof));
      // Only a build that shows the switch in sign-up asks for this. If it fails the account still stands, and the app shows it's off.
      const account = { id, findable: 0 };
      if (body.findable === true) await setFindable(c, account, true, true).catch((err) => console.error("findable at sign-up", err));
      return json({ id, token, name, handle, inviteCode, signIns: [proof.kind, ...(proof.email ? ["email"] : [])], findable: account.findable === 1, byPhone: account.findable === 1 && proof.kind === "phone", ...await ideasIds(c.env.DB, id).catch(() => null) }, 201);
    } catch (err) {
      const clash = chosen !== undefined && handleTaken(err);
      // A second try can overtake a first whose answer never arrived, and then the handle in the way is their own.
      // Their account used up the proof, and `proof_expired` is what every build answers with the sign-in page.
      if (alreadyHasAccount(err) || (clash && (await hasAccount(c.env.DB, proof)))) {
        throw new ApiError(401, "proof_expired", "You already have an account. Sign in again to open it.");
      }
      if (clash) throw takenError(chosen);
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
  onlyKeys(body, ["name", "handle", "findable", "byPhone", "ideasPings"]);
  if (body.ideasPings !== undefined && typeof body.ideasPings !== "boolean") throw new ApiError(400, "invalid_ideas_pings", "ideasPings must be true or false.");
  const changes = (body.name !== undefined && body.name !== account.name) || (body.handle !== undefined && body.handle !== account.handle);
  if (changes && (await isMuzzled(c.env.DB, account.id))) throw new ApiError(403, "muzzled", "We had to change yours after a report. Write to support@poopalz.com to pick another.");
  if (body.name !== undefined) account.name = cleanName(body.name);
  // Sending back the handle you already have is always fine, whatever today's rules say.
  if (body.handle !== undefined && body.handle !== account.handle) {
    account.handle = cleanHandle(body.handle);
    await enforce(c.env.DB, [[LIMITS.handleChangesPerAccount, account.id]]);
  }
  if (body.findable !== undefined) await setFindable(c, account, body.findable, body.byPhone);
  try {
    await c.env.DB.prepare("UPDATE accounts SET name = ?1, handle = ?2, ideas_pings = COALESCE(?4, ideas_pings) WHERE id = ?3")
      .bind(account.name, account.handle, account.id, body.ideasPings === undefined ? null : Number(body.ideasPings)).run();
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

/**
 * Is there still an account with this id? No sign-in needed: a phone asks about someone who has signed out of it, so it can
 * forget what it kept for an account deleted elsewhere. That way nothing about deleted accounts has to be remembered here.
 */
async function accountExists(c: Ctx): Promise<Response> {
  await enforce(c.env.DB, [[LIMITS.accountChecksPerIp, clientIp(c.request)]]);
  const found = await c.env.DB.prepare("SELECT 1 AS ok FROM accounts WHERE id = ?1").bind(c.params[0]).first();
  return json({ exists: found !== null });
}

async function deleteMe(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const db = c.env.DB;
  await revokeSignIns(c, account.id);
  // Before their place goes, which is how the room is found.
  await leave(c.env, account.id).catch((err) => console.error("loo failed", err));
  await deleting(c.env, { from: account.id }).catch((err) => console.error("loo failed", err));
  // Foreign keys cascade too; the explicit deletes make it independent of PRAGMA state.
  await db.batch([
    db.prepare("DELETE FROM here WHERE account_id = ?1").bind(account.id),
    db.prepare("DELETE FROM pictures WHERE from_id = ?1 OR drop_id IN (SELECT id FROM drops WHERE from_id = ?1)").bind(account.id),
    db.prepare("DELETE FROM reactions WHERE from_id = ?1 OR drop_id IN (SELECT id FROM drops WHERE from_id = ?1)").bind(account.id),
    db.prepare("DELETE FROM late WHERE account_id = ?1 OR drop_id IN (SELECT id FROM drops WHERE from_id = ?1)").bind(account.id),
    db.prepare("DELETE FROM drop_recipients WHERE to_id = ?1 OR drop_id IN (SELECT id FROM drops WHERE from_id = ?1)").bind(account.id),
    db.prepare("DELETE FROM drops WHERE from_id = ?1").bind(account.id),
    db.prepare("DELETE FROM deleted_drops WHERE from_id = ?1").bind(account.id),
    db.prepare("DELETE FROM pals WHERE account_id = ?1 OR pal_id = ?1").bind(account.id),
    db.prepare("DELETE FROM blocks WHERE account_id = ?1 OR blocked_id = ?1").bind(account.id),
    db.prepare("DELETE FROM requests WHERE from_id = ?1 OR to_id = ?1").bind(account.id),
    db.prepare("DELETE FROM invites WHERE account_id = ?1").bind(account.id),
    db.prepare("DELETE FROM findable_emails WHERE account_id = ?1").bind(account.id),
    db.prepare("DELETE FROM hidden WHERE account_id = ?1 OR hidden_id = ?1").bind(account.id),
    db.prepare("DELETE FROM devices WHERE account_id = ?1").bind(account.id),
    db.prepare("DELETE FROM missed WHERE account_id = ?1 OR from_id = ?1").bind(account.id),
    db.prepare("DELETE FROM said WHERE account_id = ?1").bind(account.id),
    db.prepare("DELETE FROM gut_logs WHERE account_id = ?1").bind(account.id),
    db.prepare("DELETE FROM bowl_keys WHERE account_id = ?1").bind(account.id),
    db.prepare("DELETE FROM sessions WHERE account_id = ?1").bind(account.id),
    db.prepare("DELETE FROM proofs WHERE subject IN (SELECT subject FROM identities WHERE account_id = ?1)").bind(account.id),
    db.prepare("DELETE FROM identities WHERE account_id = ?1").bind(account.id),
    // Before the account, which is what says which are theirs.
    ideasGo(db, account.id),
    db.prepare("DELETE FROM accounts WHERE id = ?1").bind(account.id),
  ]);
  later(c, () => deleteIdeas(c.env));
  return json({ ok: true, deleted: true });
}

const APNS_TOKEN = /^[0-9a-fA-F]{32,200}$/;
/** Firebase says only that a token is text. Today's have letters, digits, `:`, `-` and `_`. */
const FCM_TOKEN = /^[A-Za-z0-9_:.-]{20,1024}$/;

/** What to register: an iPhone's `apnsToken` and `environment`, an Android phone's `fcmToken` and `keys`, or a browser's `subscription`. */
async function readDevice(body: Record<string, unknown>): Promise<Device> {
  const keys = async (from: unknown) => {
    const found = await readKeys(from);
    if (!found) throw new ApiError(400, "invalid_keys", "Pushes to it have to be locked: keys must be {p256dh, auth}, as in a browser's push subscription.");
    return JSON.stringify(found);
  };
  if (body.subscription !== undefined) {
    const subscription = (body.subscription ?? {}) as Record<string, unknown>;
    const endpoint = readEndpoint(subscription.endpoint);
    if (!endpoint) throw new ApiError(400, "invalid_subscription", "subscription must be a browser's push subscription, from a push service we know.");
    return { apns_token: endpoint, environment: "web", keys: await keys(subscription.keys) };
  }
  if (body.fcmToken !== undefined) {
    if (typeof body.fcmToken !== "string" || !FCM_TOKEN.test(body.fcmToken)) throw new ApiError(400, "invalid_fcm_token", "fcmToken must be a Firebase registration token.");
    return { apns_token: body.fcmToken, environment: "fcm", keys: await keys(body.keys) };
  }
  const apnsToken = typeof body.apnsToken === "string" ? body.apnsToken.trim().toLowerCase() : "";
  if (!APNS_TOKEN.test(apnsToken)) throw new ApiError(400, "invalid_apns_token", "apnsToken must be a hex APNs device token.");
  const environment = body.environment ?? "production";
  if (environment !== "sandbox" && environment !== "production") {
    throw new ApiError(400, "invalid_environment", 'environment must be "sandbox" or "production".');
  }
  return { apns_token: apnsToken, environment };
}

/** Nobody has more browsers than this, and each one makes everybody's push to them slower. */
const MOST_BROWSERS = 10;

async function putDevice(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const device = await readDevice(await readJson(c.request));
  // A token belongs to one install; if it moved accounts, it moves with it.
  const db = c.env.DB;
  const put = db.prepare(
    `INSERT INTO devices (apns_token, account_id, environment, updated_at, keys) VALUES (?1, ?2, ?3, ?4, ?5)
     ON CONFLICT(apns_token) DO UPDATE SET account_id = excluded.account_id,
       environment = excluded.environment, updated_at = excluded.updated_at, keys = excluded.keys`,
  )
    .bind(device.apns_token, account.id, device.environment, nowIso(), device.keys ?? null);
  const drop = db.prepare(`DELETE FROM devices WHERE account_id = ?1 AND environment = 'web' AND apns_token NOT IN
    (SELECT apns_token FROM devices WHERE account_id = ?1 AND environment = 'web' ORDER BY updated_at DESC, rowid DESC LIMIT ${MOST_BROWSERS})`).bind(account.id);
  await db.batch(device.environment === "web" ? [put, drop] : [put]);
  later(c, () => sendMissed(c.env, account.id, device));
  const { apns_token: token, environment } = device;
  return json({ device: environment === "fcm" ? { fcmToken: token } : environment === "web" ? { endpoint: token } : { apnsToken: token, environment } }, 201);
}

async function deleteDevice(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const token = decodeURIComponent(c.params[0]);
  await c.env.DB.prepare("DELETE FROM devices WHERE apns_token IN (?1, lower(?1)) AND account_id = ?2").bind(token, account.id).run();
  return json({ ok: true });
}

/** How old a queued drop's client time may be. Older ones are refused: a day-old "I'm pooping" helps nobody. */
const MAX_DROP_AGE_MS = 24 * 60 * 60 * 1000;
const CLIENT_ID = /^[A-Za-z0-9_-]{8,64}$/;

/**
 * Deletes one of your poos and everything about it. `:id` can be the `clientId` it was sent with, as a phone that never
 * heard back has nothing else. It's the same answer whether or not there was one, and a late retry of it is refused.
 */
async function deleteDrop(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const db = c.env.DB;
  const key = decodeURIComponent(c.params[0]);
  if (!CLIENT_ID.test(key)) throw new ApiError(404, "drop_not_found", "No such drop.");
  await enforce(db, [
    [LIMITS.logWritesPerAccount, account.id],
    [LIMITS.logWritesPerIp, clientIp(c.request)],
  ]);
  // Kept first, so a send still on its way can't bring it back.
  await db.prepare("INSERT OR IGNORE INTO deleted_drops (from_id, key, at) VALUES (?1, ?2, ?3)").bind(account.id, key, nowIso()).run();
  // One key can be two drops: a 🚨 their phone never heard about, and what it turned out to be for fewer pals.
  const { results: drops } = await db.prepare(
    `WITH mine AS (SELECT id, client_id, landed_id FROM drops WHERE from_id = ?1),
      hit AS (SELECT * FROM mine WHERE id = ?2 OR client_id = ?2 OR landed_id = ?2)
      SELECT id FROM hit UNION SELECT m.id FROM mine m JOIN hit h ON m.client_id = h.landed_id OR m.landed_id = h.client_id`,
  ).bind(account.id, key).all<{ id: string }>();
  for (const { id } of drops) {
    // Before their place goes, which is how the room is found.
    await leave(c.env, account.id, id).catch((err) => console.error("loo failed", err));
    await deleting(c.env, { drop: id }).catch((err) => console.error("loo failed", err));
    await db.batch([
      db.prepare("INSERT OR IGNORE INTO deleted_drops (from_id, key, at) SELECT d.from_id, k.value, ?2 FROM drops d, json_each(json_array(d.id, d.client_id, d.landed_id)) k WHERE d.id = ?1 AND k.value IS NOT NULL").bind(id, nowIso()),
      // Only while it's there, so doing this twice takes off one.
      db.prepare("UPDATE accounts SET poo_count = MAX(poo_count - 1, 0) WHERE id = (SELECT from_id FROM drops WHERE id = ?1)").bind(id),
      ...["here", "pictures", "reactions", "answers", "late", "drop_recipients"].map((table) => db.prepare(`DELETE FROM ${table} WHERE drop_id = ?1`).bind(id)),
      db.prepare("DELETE FROM missed WHERE json_extract(payload, '$.dropId') = ?1").bind(id),
      db.prepare("DELETE FROM drops WHERE id = ?1").bind(id),
    ]);
  }
  return json({ ok: true });
}

/** When they say it happened. A clock a little ahead is clamped to now. */
function happened(at: unknown): Date {
  const when = typeof at === "string" ? Date.parse(at) : NaN;
  if (Number.isNaN(when)) throw new ApiError(400, "invalid_at", "at must be an ISO 8601 time.");
  return new Date(Math.min(when, Date.now()));
}

/**
 * Changes when one of your poos was. Nobody hears. The date it counts for in a streak, and how long a pal has to answer it,
 * stay as they were when it was sent, so this can't end a streak.
 */
async function moveDrop(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const body = await readJson(c.request);
  onlyKeys(body, ["at"]);
  const at = happened(body.at).toISOString();
  await enforce(c.env.DB, [
    [LIMITS.logWritesPerAccount, account.id],
    [LIMITS.logWritesPerIp, clientIp(c.request)],
  ]);
  const { meta } = await c.env.DB.prepare("UPDATE drops SET at = ?3, first_at = COALESCE(first_at, at), day = COALESCE(day, substr(at, 1, 10)) WHERE id = ?1 AND from_id = ?2")
    .bind(decodeURIComponent(c.params[0]), account.id, at).run();
  if (meta.changes === 0) throw new ApiError(404, "drop_not_found", "No such drop.");
  return json({ ok: true, at });
}

/** We changed their name, handle or words after a report. */
const isMuzzled = async (db: D1Database, id: string): Promise<boolean> =>
  (await db.prepare("SELECT 1 FROM accounts WHERE id = ?1 AND muzzled = 1").bind(id).first()) !== null;

interface DropRow { id: string; type: PooType; at: string; words: string | null; our_line: string | null; recipient_count: number }
const A_DROP = "SELECT d.id, d.type, d.at, d.words, d.our_line, (SELECT COUNT(*) FROM drop_recipients r WHERE r.drop_id = d.id) AS recipient_count FROM drops d";

/** Their build can read a kind it doesn't know. */
const anyKind = (c: Ctx): boolean => c.request.headers.get(KINDS) === "any";

const existingDrop = (db: D1Database, accountId: string, clientId: string) =>
  db.prepare(`${A_DROP} WHERE d.from_id = ?1 AND (d.client_id = ?2 OR d.landed_id = ?2) ORDER BY d.landed_id IS ?2 DESC LIMIT 1`).bind(accountId, clientId).first<DropRow>();

/** What a drop said, with its sender's name in it: their own words, or our line. Neither on one from before we kept lines. */
const saying = ({ words, our_line }: Pick<DropRow, "words" | "our_line">, name: string) => (words !== null ? { words } : our_line !== null ? { ourLine: named(our_line, name) } : {});
const answer = (c: Ctx, { id, type, at, recipient_count, ...said }: DropRow, name: string) => ({ id, type: readable(type, anyKind(c)), at, recipientCount: recipient_count, ...saying(said, name) });
const already = (c: Ctx, drop: DropRow, name: string): Response => json({ drop: answer(c, drop, name), duplicate: true }, 200);

const deletedOne = () => new ApiError(410, "drop_deleted", "You deleted that one.");

async function createDrop(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const body = await readJson(c.request);
  // Only the type is ever shared. Anything else (Bristol type, colour, notes...) is refused outright.
  // clientId and at are the app outbox's idempotency key and the time the drop happened.
  // `with` is the drop they came in on: "me too".
  // `too` is a drop they're answering with theirs, from the feed. `day` is the date where they are.
  // `loo` is from builds that can share one: "pals", or "anyone" once they've been told strangers can turn up.
  // `brewed` is their own 🚨 that this turned out to be. It becomes that drop instead of making another.
  // With both `at` and `loo` it's a first try that was slow to start. One from the outbox has no `loo`.
  // `earlier` is one they forgot to send, from any time before now. It goes in the feed, and nobody is told.
  onlyKeys(body, ["type", "to", "clientId", "at", "with", "too", "day", "loo", "line", "words", "brewed", "earlier"]);
  if (body.line !== undefined && !(Number.isInteger(body.line) && (body.line as number) >= 0)) throw new ApiError(400, "invalid_line", "line must be a whole number.");
  if (body.loo !== undefined && body.loo !== "pals" && body.loo !== "anyone") throw new ApiError(400, "invalid_loo", 'loo must be "pals" or "anyone".');
  if (body.with !== undefined && typeof body.with !== "string") throw new ApiError(400, "invalid_with", "with must be a drop's id.");
  if (body.too !== undefined && typeof body.too !== "string") throw new ApiError(400, "invalid_too", "too must be a drop's id.");
  if (body.brewed !== undefined && typeof body.brewed !== "string") throw new ApiError(400, "invalid_brewed", "brewed must be a drop's id.");
  if (!isPooType(body.type)) throw new ApiError(400, "invalid_type", `type must be one of the ${POO_TYPES.length} poo types.`);
  const type = body.type;
  const db = c.env.DB;
  const earlier = body.earlier === true;
  if (body.earlier !== undefined && !earlier) throw new ApiError(400, "invalid_earlier", "earlier must be true, or left out.");
  if (earlier && (body.at === undefined || type === "warning" || [body.with, body.too, body.loo, body.brewed].some((it) => it !== undefined))) {
    throw new ApiError(400, "invalid_earlier", "One from earlier needs its time. It can't be a warning, answer another, or go in a loo.");
  }

  let clientId: string | null = null;
  let brewed = body.brewed as string | undefined;
  /** It has the key of a 🚨 that did arrive, though their phone never heard. */
  let sameKey = false;
  if (body.clientId !== undefined) {
    if (typeof body.clientId !== "string" || !CLIENT_ID.test(body.clientId)) {
      throw new ApiError(400, "invalid_client_id", "clientId must be 8 to 64 letters, digits, - or _.");
    }
    clientId = body.clientId;
    if (await db.prepare("SELECT 1 FROM deleted_drops WHERE from_id = ?1 AND key = ?2").bind(account.id, clientId).first()) {
      throw deletedOne();
    }
    // A retry of a drop we already have: answer with the original, send nothing again.
    const again = await existingDrop(db, account.id, clientId);
    if (again?.type === "warning" && type !== "warning") [brewed, sameKey] = [again.id, true];
    else if (again) return already(c, again, account.name);
  }

  const arrived = nowIso();
  let at = arrived;
  if (body.at !== undefined) {
    const when = happened(body.at);
    if (!earlier && when.getTime() < Date.now() - MAX_DROP_AGE_MS) throw new ApiError(400, "stale_drop", "That drop is more than a day old.");
    at = when.toISOString();
  }

  const { results: palRows } = await db.prepare("SELECT pal_id FROM pals WHERE account_id = ?1").bind(account.id).all<{ pal_id: string }>();
  const palIds = new Set(palRows.map((r) => r.pal_id));
  let recipients: string[];
  if (body.to === "all") {
    recipients = [...palIds];
  } else if (Array.isArray(body.to) && (body.to.length > 0 || brewed) && body.to.every((x) => typeof x === "string")) {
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

  // A poo always goes out. Words that can't go with it are left behind, and the answer says so.
  const words = body.words === undefined || (await isMuzzled(db, account.id)) ? null : cleanWords(body.words);
  const says: Says = { line: (body.line as number | undefined) ?? Math.floor(Math.random() * 100), ...(words && { words }) };
  // Nobody got a line about one from earlier, so it has none unless its sender picked one.
  const our_line = words || (earlier && body.line === undefined) ? null : ourLine(type, says.line);
  const landing = () => (brewed && type !== "warning" ? land(db, account.id, brewed, type, clientId, body.words === undefined ? undefined : words, our_line, recipients, recipients.length > 0 && !sameKey) : null);
  let landed = await landing();
  // It landed already, on another phone of theirs.
  if (landed && !landed.now && recipients.length === 0) return already(c, landed, account.name);
  // Or the same one got here twice at once, from the app and from iOS, and the other landed it.
  const twin = landed && !landed.now && clientId ? await existingDrop(db, account.id, clientId) : null;
  if (twin && twin.type !== "warning") return already(c, twin, account.name);
  let id: string = crypto.randomUUID();
  while (!landed?.now) try {
    // Unless it was deleted since we looked, or it's what a deleted 🚨 turned out to be. Then the rest finds no drop to go with.
    const [made] = await db.batch([
      db.prepare("INSERT INTO drops (id, from_id, type, at, client_id, landed_id, day, words, our_line, earlier) SELECT ?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?11 WHERE NOT EXISTS (SELECT 1 FROM deleted_drops WHERE from_id = ?2 AND key IN (?5, ?6, ?10))")
        .bind(id, account.id, type, at, sameKey ? null : clientId, sameKey ? clientId : null, dayOf(body.day, at), words, our_line, brewed ?? null, earlier ? 1 : 0),
      ...recipients.map((to) => db.prepare("INSERT INTO drop_recipients (drop_id, to_id) SELECT id, ?2 FROM drops WHERE id = ?1").bind(id, to)),
      db.prepare("UPDATE accounts SET poo_count = poo_count + 1 WHERE id = ?1 AND EXISTS (SELECT 1 FROM drops WHERE id = ?2)").bind(account.id, id),
    ]);
    if (made.meta.changes === 0) throw deletedOne();
    break;
  } catch (err) {
    if (err instanceof ApiError) throw err;
    // Two with one key raced, and the unique index let one in. A retry is answered with it. A 🚨 lands.
    const again = clientId && (await existingDrop(db, account.id, clientId));
    if (!again) throw err;
    if (sameKey || again.type !== "warning" || type === "warning") return already(c, again, account.name);
    [brewed, sameKey] = [again.id, true];
    landed = await landing();
  }
  if (landed?.now) id = landed.id;

  if (earlier) {
    later(c, () => addOne(db, "added_earlier"));
    return json({ drop: answer(c, { id, type, at, words, our_line, recipient_count: recipients.length }, account.name) }, 201);
  }

  // One from the outbox has no loo. If the loo fails, the pals are still told, and the phone asks again when it opens its line.
  const mine = { id, type, at };
  // Whoever answered the 🚨 hears how it ended, and anybody they picked this time. With its key, they only picked once.
  const picked = landed?.now && sameKey ? landed.added : recipients;
  const toTell = landed?.now ? [...new Set([...picked, ...landed.answered])].filter((one) => palIds.has(one)) : recipients;
  const told = landed?.now ? landed.told : recipients;
  let seated: Seated | null = null;
  let because: Because | null = null;
  const sitDown = async () => {
    if (typeof answering === "string") await answered(db, answering, account.id);
    if (body.with !== undefined || landed?.now) seated = await goToo(c.env, account, mine, told, body.at !== undefined && body.loo === undefined);
    // Not in there any more: everybody else has just flushed, or their line is down.
    if (!seated && body.loo !== undefined && told.length > 0) {
      seated = await goIn(c.env, account, mine, { v: 2, strangers: body.loo === "anyone", anyKind: anyKind(c) });
    }
  };
  const answering = body.with ?? body.too;
  try {
    // Whose poo they're answering, if they were told about it.
    const theirs = typeof answering === "string" ? await canSeeDrop(db, answering, account.id).catch(() => null) : null;
    if (theirs) because = { of: theirs.from_id, streak: (await rise(db, theirs.from_id, account.id, sitDown))[1] };
    else await sitDown();
  } catch (err) {
    console.error("loo failed", err);
  }
  // Somebody whose 🚨 has landed was in there already. How it ended is news from now, or it would count as older than the 🚨.
  await tell(c, account, landed?.now ? { ...mine, at: arrived } : mine, landed?.now && landed.words ? { ...says, words: landed.words } : says, toTell, seated, because, landed?.now === true);
  if (landed?.now) {
    later(c, () => addOne(db, "brewed_landed"));
    return json({ drop: answer(c, landed, account.name) }, 201);
  }
  later(c, () => addOne(db, words ? "sent_own_words" : "sent_our_line"));
  if (type === "warning") later(c, () => addOne(db, "brewed"));
  return json({ drop: answer(c, { id, type, at, words, our_line, recipient_count: recipients.length }, account.name) }, 201);
}

/**
 * Turns somebody's 🚨 into what it turned out to be: the same drop, at the same time, with the same reactions. `now` is
 * false when it had already landed. Null when this is a poo like any other: the 🚨 isn't one of theirs, or somebody who
 * heard it is being left out this time. `words` stay as they were when undefined, and never reach anybody new. `toAll`:
 * everybody who was told of the 🚨 is told how it ended.
 */
async function land(db: D1Database, accountId: string, id: string, type: PooType, clientId: string | null, words: string | null | undefined, ourLine: string | null, to: string[], toAll: boolean) {
  const { results } = await db.prepare("SELECT to_id AS id FROM drop_recipients WHERE drop_id = ?1").bind(id).all<{ id: string }>();
  const told = results.map((row) => row.id);
  if (to.length > 0 && !told.every((one) => to.includes(one))) return null;
  const added = to.filter((one) => !told.includes(one));
  const brewing = "id = ?1 AND from_id = ?2 AND type = 'warning' AND COALESCE(first_at, at) > ?3";
  const since = new Date(Date.now() - MAX_DROP_AGE_MS).toISOString();
  // All or nothing: once it has landed, sending it again tells nobody, so whoever has to hear is found in the same go.
  const [, landing, drops, answers] = await db.batch<unknown>([
    db.prepare(`INSERT OR IGNORE INTO drop_recipients (drop_id, to_id) SELECT ?1, value FROM json_each(?4) WHERE EXISTS (SELECT 1 FROM drops WHERE ${brewing})`)
      .bind(id, accountId, since, JSON.stringify(added)),
    db.prepare(`UPDATE drops SET type = ?4, landed_id = ?5, words = CASE WHEN ?6 THEN words ELSE ?7 END, our_line = CASE WHEN ?6 AND words IS NOT NULL THEN NULL ELSE ?8 END, landed_to_all = ?9 WHERE ${brewing}`)
      .bind(id, accountId, since, type, clientId, words === undefined && added.length === 0 ? 1 : 0, words ?? null, ourLine, toAll ? 1 : 0),
    db.prepare(`${A_DROP} WHERE d.from_id = ?1 AND d.id = ?2`).bind(accountId, id),
    db.prepare("SELECT account_id AS id FROM answers WHERE drop_id = ?1").bind(id),
  ]);
  const now = landing.meta.changes === 1;
  const drop = drops.results[0] as DropRow | undefined;
  return drop ? { ...drop, now, added, told: [...told, ...added], answered: (answers.results as { id: string }[]).map((row) => row.id) } : null;
}

/** The pal they went because of, and what that made their streak. */
interface Because { of: string; streak: number }

/** Pushes a drop to everybody told who isn't there to see it land. It says "going too" to whoever they went because of, or are sat with. */
async function tell(c: Ctx, account: Account, drop: MyDrop, says: Says, recipients: string[], seated: Seated | null, because: Because | null, landed: boolean): Promise<void> {
  const away = recipients.filter((to) => !seated?.see.includes(to));
  // Builds from before loos can only join the first person there, if they were told about that drop.
  const first = seated?.first && seated.first !== drop.id ? seated.first : null;
  // If this fails they're still told, and an older build opens the feed.
  const { results } = first
    ? await c.env.DB.prepare("SELECT to_id AS id FROM drop_recipients WHERE drop_id = ?1 UNION SELECT from_id FROM drops WHERE id = ?1").bind(first).all<{ id: string }>().catch((err) => {
      console.error("who was told failed", err);
      return { results: [] as { id: string }[] };
    })
    : { results: [] };
  const invited = new Set(results.map((row) => row.id));
  const push = (to: string[], more: { liveDropId?: string; too?: boolean; streak?: number } = {}) => {
    if (to.length > 0) notify(c, to, account.id, null, () => buildDropPush(account.name, drop.type, drop.id, says, more), drop.at);
  };
  const sat = new Set(landed ? [] : [...(because ? [because.of] : []), ...(seated?.asleep ?? [])]);
  const live = (to: string) => (first && invited.has(to) ? first : undefined);
  for (const to of away.filter((one) => sat.has(one))) push([to], { liveDropId: live(to), too: true, streak: to === because?.of ? because.streak : 0 });
  const rest = away.filter((one) => !sat.has(one));
  if (first) push(rest.filter((to) => invited.has(to)), { liveDropId: first });
  push(rest.filter((to) => !invited.has(to)));
}

/**
 * Comes in to a loo over a WebSocket: on your own drop, or on one a pal sent you, while they're there. With `late=1`, from
 * builds that can say so, also after they've gone. `return=1` is somebody back on their own after flushing.
 */
async function play(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  if (c.request.headers.get("upgrade")?.toLowerCase() !== "websocket") throw new ApiError(426, "websocket_only", "This one is a WebSocket.");
  await enforce(c.env.DB, [
    [LIMITS.playsPerAccount, account.id],
    [LIMITS.playsPerIp, clientIp(c.request)],
  ]);
  const drop = await canSeeDrop(c.env.DB, decodeURIComponent(c.params[0]), account.id);
  if (!drop) throw new ApiError(404, "drop_not_found", "No such drop.");
  const loo = c.url.searchParams.get("loo");
  const build = { v: loo === null ? 1 : 2, strangers: loo === "anyone", anyKind: anyKind(c) } as const;
  const late = build.v === 2 && c.url.searchParams.get("late") === "1";
  const back = c.url.searchParams.get("back");
  if (drop.from_id === account.id) {
    // Whichever build they last went with, as one from before this couldn't show them who came.
    later(c, () => c.env.DB.prepare("UPDATE accounts SET comes_back = ?2 WHERE id = ?1 AND comes_back <> ?2").bind(account.id, late ? 1 : 0).run());
    if (!late || c.url.searchParams.get("return") !== "1") return letIn(c, account, await goIn(c.env, account, drop, build));
    const seated = await comeBack(c.env, account, drop, build, back);
    const line = await letIn(c, account, seated);
    if (back === null) later(c, () => addOne(c.env.DB, seated!.met ? "came_back_to_pal" : "came_back_after_pal"));
    return line;
  }
  const [seated, streak] = await rise(c.env.DB, drop.from_id, account.id, () => visit(c.env, account, drop, build, back, late));
  const line = await letIn(c, account, seated);
  later(c, () => (seated!.late === drop.id ? tellLate(c, account, drop, seated!) : tellCompany(c, account, { of: drop.from_id, streak })));
  return line;
}

/** How long after a poo a pal coming in on it is worth a ping. */
const LATE_PING_WITHIN_MS = 3_600_000;

/** A pal came in after they'd flushed. They hear once for each pal and poo, unless they muted that pal, have been in there with them, are looking, or are on another poo by now. */
async function tellLate(c: Ctx, account: Account, drop: MyDrop & { from_id: string }, seated: Seated): Promise<void> {
  const db = c.env.DB;
  if (Date.now() - Date.parse(drop.at) > LATE_PING_WITHIN_MS || seated.met) return;
  const { meta } = await db
    .prepare(
      `UPDATE late SET pinged = 1 WHERE drop_id = ?1 AND account_id = ?2 AND pinged = 0 AND seen = 0
         AND NOT EXISTS (SELECT 1 FROM pals WHERE account_id = ?3 AND pal_id = ?2 AND muted = 1)
         AND NOT EXISTS (SELECT 1 FROM here WHERE account_id = ?3 AND drop_id IS NOT NULL)`,
    )
    .bind(drop.id, account.id, drop.from_id)
    .run();
  if (!meta.changes) return;
  const { results } = await db
    .prepare(
      `SELECT a.name FROM late l JOIN accounts a ON a.id = l.account_id JOIN pals p ON p.account_id = ?3 AND p.pal_id = l.account_id AND p.muted = 0
       WHERE l.drop_id = ?1 AND l.pinged = 1 AND (l.seen = 0 OR l.account_id = ?2)
         AND NOT EXISTS (SELECT 1 FROM blocks WHERE (account_id = ?3 AND blocked_id = l.account_id) OR (account_id = l.account_id AND blocked_id = ?3)) ORDER BY l.account_id = ?2 DESC, l.came_at DESC`,
    )
    .bind(drop.id, account.id, drop.from_id)
    .all<{ name: string }>();
  if (results.length > 0) notify(c, [drop.from_id], account.id, "late", (line) => buildLatePush(results.map((row) => row.name), drop.id, line));
}

/** Who came after they'd flushed, and what they left, that they haven't been shown. */
async function waiting(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const { results } = await c.env.DB
    .prepare(
      `SELECT l.drop_id, l.account_id, a.name, l.came_at, l.left_at, l.things, d.type, d.at,
         EXISTS (SELECT 1 FROM here h JOIN here mine ON mine.loo = h.loo WHERE mine.account_id = ?1 AND h.account_id = l.account_id AND h.loo = l.loo
           AND (h.drop_id IS NULL OR EXISTS (SELECT 1 FROM drop_recipients WHERE drop_id = h.drop_id AND to_id = ?1))) AS here
       FROM late l
         JOIN drops d ON d.id = l.drop_id JOIN accounts a ON a.id = l.account_id JOIN pals p ON p.account_id = ?1 AND p.pal_id = l.account_id
       WHERE d.from_id = ?1 AND l.seen = 0 AND l.came_at > ?2
         AND NOT EXISTS (SELECT 1 FROM blocks WHERE (account_id = ?1 AND blocked_id = l.account_id) OR (account_id = l.account_id AND blocked_id = ?1)) ORDER BY l.came_at LIMIT 50`,
    )
    .bind(account.id, new Date(Date.now() - WAITS_FOR_MS).toISOString())
    .all<{ drop_id: string; account_id: string; name: string; came_at: string; left_at: string; things: string; type: PooType; at: string; here: number }>();
  return json({
    visits: results.map((row) => ({
      dropId: row.drop_id, type: readable(row.type, anyKind(c)), at: row.at, from: { id: row.account_id, name: row.name }, came: row.came_at, left: row.left_at, here: row.here === 1,
      things: (JSON.parse(row.things) as Waiting[]).map((thing) => ({ ...thing, kind: readable(thing.kind as PooType, anyKind(c)) })),
    })),
  });
}

/** Their phone has shown them these. Anything chucked in since then still waits, without the `things` they've been shown. */
async function sawWaiting(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const body = await readJson(c.request);
  onlyKeys(body, ["visits"]);
  const visits = body.visits;
  if (!Array.isArray(visits) || visits.length > 50 || !visits.every((one) => [one?.dropId, one?.from, one?.left].every((it) => typeof it === "string") && isShown(one.things))) {
    throw new ApiError(400, "invalid_visits", "visits must be up to 50 of {dropId, from, left, things?}.");
  }
  await enforce(c.env.DB, [
    [LIMITS.logWritesPerAccount, account.id],
    [LIMITS.logWritesPerIp, clientIp(c.request)],
  ]);
  if (visits.length > 0) {
    await c.env.DB.batch(visits.flatMap((one) => [
      c.env.DB
        .prepare("UPDATE late SET seen = 1, things = '[]' WHERE drop_id = ?1 AND account_id = ?2 AND left_at <= ?3 AND drop_id IN (SELECT id FROM drops WHERE from_id = ?4)")
        .bind(one.dropId, one.from, one.left, account.id),
      c.env.DB
        .prepare(
          `UPDATE late SET things = (SELECT json_group_array(json(one.value)) FROM json_each(late.things) AS one WHERE NOT EXISTS (
             SELECT 1 FROM json_each(?5) AS shown
             WHERE json_extract(shown.value, '$.id') = json_extract(one.value, '$.id') AND json_extract(shown.value, '$.kind') = json_extract(one.value, '$.kind')
               AND json_extract(shown.value, '$.emoji') IS json_extract(one.value, '$.emoji') AND json_extract(shown.value, '$.picture') IS json_extract(one.value, '$.picture')))
           WHERE drop_id = ?1 AND account_id = ?2 AND left_at > ?3 AND drop_id IN (SELECT id FROM drops WHERE from_id = ?4)`,
        )
        .bind(one.dropId, one.from, one.left, account.id, JSON.stringify(one.things ?? [])),
    ]));
  }
  return json({ ok: true });
}

/** The whole of each thing, because its ID can be used again for another. */
const isShown = (things: unknown) =>
  things === undefined ||
  (Array.isArray(things) && things.length <= 50 &&
    things.every((one) => [one?.id, one?.kind, one?.emoji ?? "", one?.picture ?? ""].every((it) => typeof it === "string" && it.length <= 64)));

async function letIn(c: Ctx, account: Account, seated: Seated | null): Promise<Response> {
  const line = seated && (await open(c.env, account.id));
  if (!line) throw new ApiError(409, "not_there", "They've finished.");
  return line;
}

/** Tells whoever is sat there with their phone away that a pal has come in. Pals they muted aren't named. */
async function tellCompany(c: Ctx, account: Account, because: Because): Promise<void> {
  for (const { id, drop, who } of await company(c.env, account.id)) {
    const { results } = await c.env.DB.prepare("SELECT pal_id AS id FROM pals WHERE account_id = ?1 AND muted = 1").bind(id).all<{ id: string }>();
    const names = who.filter((one) => !results.some((muted) => muted.id === one.id)).map((one) => one.name);
    if (names.length > 0) notify(c, [id], account.id, "company", (line) => buildCompanyPush(names, drop, line, id === because.of ? because.streak : 0));
  }
}

/** They flushed while their line was down. */
async function stopPlaying(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  await leave(c.env, account.id, decodeURIComponent(c.params[0]));
  return json({ ok: true });
}

interface FeedRow {
  id: string;
  type: string;
  at: string;
  words: string | null;
  our_line: string | null;
  picture: string | null;
  details: string | null;
  from_id: string;
  from_name: string;
  from_handle: string;
  here: number;
}

async function feed(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const db = c.env.DB;
  const before = c.url.searchParams.get("before");
  // The last one's time and id, as people pick round times and two can be at the same one. Older apps' pages may have only a time.
  const [time, last = ""] = before?.split("_") ?? [];
  if (time && Number.isNaN(Date.parse(time))) throw new ApiError(400, "invalid_before", "before must be a page's nextBefore.");
  const beforeIso = time ? new Date(time).toISOString() : "9999-12-31T23:59:59.999Z";
  const rawLimit = Number(c.url.searchParams.get("limit") ?? 50);
  const limit = Number.isFinite(rawLimit) ? Math.min(90, Math.max(1, Math.floor(rawLimit))) : 50;

  const { results: rows } = await db
    .prepare(
      `SELECT d.id, d.type, d.at, d.words, d.our_line, d.picture, (SELECT details FROM drop_recipients WHERE drop_id = d.id AND to_id = ?1) AS details, a.id AS from_id, a.name AS from_name, a.handle AS from_handle,
              EXISTS (SELECT 1 FROM here h WHERE h.drop_id = d.id AND h.at > ?4 AND NOT EXISTS (
                SELECT 1 FROM here x JOIN blocks b
                  ON (b.account_id = ?1 AND b.blocked_id = x.account_id) OR (b.account_id = x.account_id AND b.blocked_id = ?1)
                WHERE x.loo = h.loo)) AS here
       FROM drops d JOIN accounts a ON a.id = d.from_id
       WHERE (d.at < ?2 OR (d.at = ?2 AND d.id < ?5)) AND (d.from_id = ?1 OR d.id IN (SELECT drop_id FROM drop_recipients WHERE to_id = ?1))
       ORDER BY d.at DESC, d.id DESC
       LIMIT ?3`,
    )
    .bind(account.id, beforeIso, limit, new Date(Date.now() - LONGEST_MS).toISOString(), last)
    .all<FeedRow>();

  const reactionsByDrop = new Map<string, Array<{ from: { id: string; name: string }; emoji: string; picture?: string; at: string }>>();
  if (rows.length > 0) {
    const ids = rows.map((r) => r.id);
    const placeholders = ids.map((_, i) => `?${i + 2}`).join(",");
    // Show a reaction to me if I sent the drop, I reacted, or the reactor is my pal. Older apps let people react to their
    // own, and those are left out for everybody.
    const { results } = await db
      .prepare(
        `SELECT r.drop_id, r.emoji, r.picture, r.at, a.id AS from_id, a.name AS from_name
         FROM reactions r JOIN accounts a ON a.id = r.from_id JOIN drops d ON d.id = r.drop_id
         WHERE r.drop_id IN (${placeholders})
           AND r.from_id != d.from_id
           AND (d.from_id = ?1 OR r.from_id = ?1 OR r.from_id IN (SELECT pal_id FROM pals WHERE account_id = ?1))
         ORDER BY r.at ASC`,
      )
      .bind(account.id, ...ids)
      .all<{ drop_id: string; emoji: string; picture: string | null; at: string; from_id: string; from_name: string }>();
    for (const r of results) {
      const list = reactionsByDrop.get(r.drop_id) ?? [];
      list.push({ from: { id: r.from_id, name: r.from_name }, emoji: r.emoji, ...(r.picture && { picture: r.picture }), at: r.at });
      reactionsByDrop.set(r.drop_id, list);
    }
  }

  const items = rows.map((r) => ({
    id: r.id,
    from: { id: r.from_id, name: r.from_name, handle: r.from_handle },
    type: readable(r.type, anyKind(c)),
    at: r.at,
    mine: r.from_id === account.id,
    ...saying(r, r.from_name),
    ...(r.picture !== null && { picture: r.picture }),
    // Only ever the ones locked for whoever is asking.
    ...(r.details !== null && { details: JSON.parse(r.details) }),
    // Still in their loo, so a pal can go in. Where a block keeps you out it looks like they've gone, so it gives nobody away.
    here: r.here === 1,
    reactions: reactionsByDrop.get(r.id) ?? [],
  }));
  const end = rows.length === limit ? rows[rows.length - 1] : null;
  const nextBefore = end && `${end.at}_${end.id}`;
  return json({ items, nextBefore });
}

/** `at` is when it was sent: changing its time later doesn't open its loo again, or shut a pal out. */
async function canSeeDrop(db: D1Database, dropId: string, accountId: string): Promise<(MyDrop & { from_id: string }) | null> {
  return db
    .prepare(
      `SELECT d.id, COALESCE(d.first_at, d.at) AS at, d.from_id, d.type FROM drops d WHERE d.id = ?1
       AND (d.from_id = ?2 OR EXISTS (SELECT 1 FROM drop_recipients WHERE drop_id = ?1 AND to_id = ?2))`,
    )
    .bind(dropId, accountId)
    .first<MyDrop & { from_id: string }>();
}

async function react(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const dropId = decodeURIComponent(c.params[0]);
  const body = await readJson(c.request);
  const emoji = body.picture === undefined ? normalizeEmoji(body.emoji) : PICTURE_EMOJI;
  if (!emoji) throw new ApiError(400, "invalid_emoji", "emoji must be one emoji.");
  const db = c.env.DB;
  const drop = await canSeeDrop(db, dropId, account.id);
  if (!drop) throw new ApiError(404, "drop_not_found", "No such drop.");
  await enforce(db, [
    [LIMITS.reactionsPerAccount, account.id],
    [LIMITS.reactionsPerIp, clientIp(c.request)],
  ]);
  if (body.picture !== undefined && !(await isTheirPicture(db, body.picture, dropId, account.id))) throw new ApiError(400, "invalid_picture", "No such picture.");
  const picture = (body.picture as string | undefined) ?? null;
  const now = nowIso();
  const answer = (at: string) => json({ reaction: { dropId, from: { id: account.id, name: account.name }, emoji, ...(picture && { picture }), at } }, 201);
  // Nobody reacts to their own. Older apps still offer it and show an error if it fails, so they hear yes and it isn't kept.
  if (drop.from_id === account.id) return answer(now);
  // A new one keeps the time of the first: changing your mind isn't another reaction.
  const { at } = (await db
    .prepare(
      `INSERT INTO reactions (drop_id, from_id, emoji, at, picture) VALUES (?1, ?2, ?3, ?4, ?5)
       ON CONFLICT(drop_id, from_id) DO UPDATE SET emoji = excluded.emoji, picture = excluded.picture RETURNING at`,
    )
    .bind(dropId, account.id, emoji, now, picture)
    .first<{ at: string }>())!;
  // The reaction is saved, so asking again wouldn't tell them. They hear now, without the streak if that failed.
  const [, streak] = await rise(db, drop.from_id, account.id, () => answered(db, dropId, account.id)).catch((err) => {
    console.error("streak failed", err);
    later(c, () => again(() => answered(db, dropId, account.id)));
    return [null, 0] as const;
  });
  const seen = await reacted(c.env, dropId, account.name, emoji, picture, at, body.thrown === true);
  later(c, () => addOne(db, picture ? "reacted_picture" : (REACTION_EMOJI as readonly string[]).includes(emoji) ? "reacted_quick" : "reacted_any"));
  // Changing your mind isn't news.
  const kind = picture ? "picture" : "reaction";
  if (!seen && at === now) notify(c, [drop.from_id], account.id, kind, (line) => buildReactionPush(account.name, emoji, dropId, kind, line, streak));
  return answer(at);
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
  ["GET", /^\/health$/, async ({ env }) => json({ ok: true, commit: env.COMMIT })],
  ["POST", /^\/v1\/accounts$/, proven("account", signInWith, createAccount)],
  ["GET", /^\/v1\/accounts\/([^/]+)$/, accountExists],
  ["POST", /^\/v1\/signin$/, proven("signin", signInWith, postSignIn)],
  ["POST", /^\/v1\/signin\/code$/, proven("code", signInWith, postSignInCode)],
  ["POST", /^\/v1\/signin\/email$/, postSignInEmail],
  ["POST", /^\/v1\/app\/challenge$/, (c) => postChallenge(signInWith(c), c.request)],
  ["POST", /^\/v1\/app\/keys$/, (c) => postKey(signInWith(c), c.request)],
  ["DELETE", /^\/v1\/session$/, deleteSession],
  ["POST", /^\/v1\/events$/, postEvents],
  ["POST", /^\/v1\/diagnostics$/, postDiagnostics],
  ["GET", /^\/v1\/handles\/([^/]+)$/, checkHandle],
  ["GET", /^\/v1\/invites\/([^/]+)$/, getInvite],
  ["POST", /^\/v1\/invites$/, createInvite],
  ["POST", /^\/v1\/invites\/([^/]+)\/sent$/, inviteSent],
  ["DELETE", /^\/v1\/invites\/([^/]+)$/, cancelInvite],
  ["POST", /^\/v1\/me\/invite-code$/, newInviteCode],
  ["GET", /^\/v1\/me$/, getMe],
  ["PATCH", /^\/v1\/me$/, patchMe],
  ["DELETE", /^\/v1\/me$/, deleteMe],
  ["GET", /^\/v1\/log$/, getLog],
  ["PUT", /^\/v1\/log$/, putLog],
  ["DELETE", /^\/v1\/log$/, deleteLog],
  ["GET", /^\/v1\/bowl$/, getBowl],
  ["PUT", /^\/v1\/bowl\/key$/, putBowlKey],
  ["GET", /^\/v1\/ideas\/news$/, ideasAddress],
  ["POST", /^\/v1\/ideas\/news$/, ideasNews],
  ["POST", /^\/v1\/devices$/, putDevice],
  ["DELETE", /^\/v1\/devices\/([^/]+)$/, deleteDevice],
  ["POST", /^\/v1\/pals$/, addPal],
  ["GET", /^\/v1\/pals$/, listPals],
  ["POST", /^\/v1\/pals\/find$/, proven("find", signInWith, findPals)],
  ["DELETE", /^\/v1\/suggestions\/([^/]+)$/, hideSuggestion],
  ["PATCH", /^\/v1\/pals\/([^/]+)$/, patchPal],
  ["DELETE", /^\/v1\/pals\/([^/]+)$/, removePal],
  ["POST", /^\/v1\/requests$/, askPal],
  ["POST", /^\/v1\/requests\/([^/]+)\/accept$/, acceptRequest],
  ["DELETE", /^\/v1\/requests\/([^/]+)$/, declineRequest],
  ["POST", /^\/v1\/blocks$/, blockAccount],
  ["POST", /^\/v1\/drops$/, createDrop],
  ["PATCH", /^\/v1\/drops\/([^/]+)$/, moveDrop],
  ["DELETE", /^\/v1\/drops\/([^/]+)$/, deleteDrop],
  ["GET", /^\/v1\/drops\/([^/]+)\/play$/, play],
  ["DELETE", /^\/v1\/drops\/([^/]+)\/play$/, stopPlaying],
  ["PUT", /^\/v1\/drops\/([^/]+)\/details$/, putDetails],
  ["GET", /^\/v1\/waiting$/, waiting],
  ["POST", /^\/v1\/waiting\/seen$/, sawWaiting],
  ["GET", /^\/v1\/feed$/, feed],
  ["POST", /^\/v1\/drops\/([^/]+)\/reactions$/, react],
  ["DELETE", /^\/v1\/drops\/([^/]+)\/reactions$/, unreact],
  ["POST", /^\/v1\/drops\/([^/]+)\/pictures$/, postPicture],
  ["GET", /^\/v1\/pictures\/([^/]+)$/, getPicture],
];

export default {
  /**
   * Mail to support@poopalz.com, our own reports included. Tells whoever answers it, always from our own address so
   * their mailbox knows the sender, and passes the original on to the owner. If either fails, the sender's server tries again.
   */
  async email(message: Pick<ForwardableEmailMessage, "from" | "raw" | "forward">, env: Env): Promise<void> {
    const { EMAIL, EMAIL_FROM, REPORTS_TO, OWNER_EMAIL } = env;
    if (!EMAIL || !EMAIL_FROM || !REPORTS_TO || !OWNER_EMAIL) throw new Error("support mail isn't set up");
    const mail = await PostalMime.parse(message.raw);
    const sender = mail.from?.address || message.from;
    // Telling whoever answers about their own mail would send it round in circles.
    if (sender.toLowerCase() === REPORTS_TO.toLowerCase()) return void (await message.forward(OWNER_EMAIL));
    const files = mail.attachments.map((file) => file.filename ?? file.mimeType).join(", ");
    const told = EMAIL.send({
      from: { email: EMAIL_FROM, name: "Poopalz support" }, to: REPORTS_TO, replyTo: sender || undefined, subject: mail.subject || "(no subject)",
      text: `From: ${sender || "unknown"}\n${files && `Attached, only in the owner's copy: ${files}\n`}\n${mail.text || mail.html || "(empty)"}`,
    });
    const failed = (await Promise.allSettled([told, message.forward(OWNER_EMAIL)])).find((one) => one.status === "rejected");
    if (failed) throw failed.reason;
  },

  /** Tells PostHog yesterday's totals, takes down what deleted accounts left on the idea board, and clears out what has expired: sign-in proofs, app keys no phone uses any more, pictures that were only thrown or have been taken back, rate-limit counts with their IP addresses, crash reports, and who old invites went to. */
  async scheduled(_event: ScheduledController, env: Env): Promise<void> {
    await sendShared(env.DB, { app: "poopalz", key: env.POSTHOG_KEY }).catch((err) => console.error("PostHog didn't take the totals", err));
    await deleteIdeas(env).catch((err) => console.error("ideas not deleted yet", err));
    await forgetOld(env.DB);
    await env.DB.batch([
      ...clearExpired({ db: env.DB }),
      env.DB.prepare("DELETE FROM here WHERE at < ?1").bind(new Date(Date.now() - LONGEST_MS).toISOString()),
      // A day is long enough for a loo, and for somebody to report one that was taken back.
      env.DB.prepare("DELETE FROM pictures WHERE at < ?1 AND id NOT IN (SELECT picture FROM reactions WHERE picture IS NOT NULL UNION SELECT picture FROM drops WHERE picture IS NOT NULL UNION SELECT json_extract(t.value, '$.picture') FROM late l, json_each(l.things) t WHERE json_extract(t.value, '$.picture') IS NOT NULL)").bind(new Date(Date.now() - 86_400_000).toISOString()),
      // Once seen, it's only there so that nobody is pinged about the same pal twice, and nobody comes in on a poo after a day.
      env.DB.prepare("DELETE FROM late WHERE came_at < ?1 OR (seen = 1 AND came_at < ?2)").bind(new Date(Date.now() - WAITS_FOR_MS).toISOString(), new Date(Date.now() - 86_400_000).toISOString()),
      // Long enough for a send that was on its way. A phone takes what's still waiting out itself when it's deleted.
      env.DB.prepare("DELETE FROM deleted_drops WHERE at < ?1").bind(new Date(Date.now() - 2 * 86_400_000).toISOString()),
      // A changed time's old one, once neither leaves a pal time to answer that poo. One moved to today must stay as old as it was.
      env.DB.prepare("UPDATE drops SET first_at = NULL WHERE first_at < ?1 AND at < ?1").bind(new Date(Date.now() - 2 * 86_400_000).toISOString()),
      env.DB.prepare("DELETE FROM diagnostics WHERE received_at < ?1").bind(new Date(Date.now() - 90 * 86_400_000).toISOString()),
      env.DB.prepare("UPDATE invites SET to_hash = NULL, to_phone_hash = NULL WHERE (to_hash IS NOT NULL OR to_phone_hash IS NOT NULL) AND (joined_id IS NOT NULL OR created_at < ?1)").bind(new Date(Date.now() - 90 * 86_400_000).toISOString()),
    ]);
  },

  fetch: openToWebApp<Env>(async (request, env, exec) => {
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
  }),
} satisfies ExportedHandler<Env>;
