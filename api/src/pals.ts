import { picturesFrom } from "./pictures";
import { part, sittingAt } from "./loo";
import { authenticate, bearer, later, me, notify, type Account, type Ctx } from "./context";
import type { Env } from "./env";
import { claimLateInvite, invitedHash, suggestionsFor } from "./findpals";
import { ApiError, INVITE_ALPHABET, json, nowIso, onlyKeys, randomFrom, readJson } from "./http";
import { again, buildOpenedPush, buildPalPush } from "./push";
import { LIMITS, clientIp, enforce } from "./ratelimit";
import { streaks } from "./streaks";

interface Person {
  id: string;
  name: string;
  handle: string;
}

export async function areMutualPals(db: D1Database, a: string, b: string): Promise<boolean> {
  return Boolean(await db.prepare("SELECT 1 AS ok FROM pals WHERE account_id = ?1 AND pal_id = ?2").bind(a, b).first());
}

const areBlocked = (db: D1Database, a: string, b: string) =>
  db.prepare("SELECT 1 AS ok FROM blocks WHERE (account_id = ?1 AND blocked_id = ?2) OR (account_id = ?2 AND blocked_id = ?1)").bind(a, b).first();

/** Whose code it is: the link anyone can use, or one made for one person. */
const inviterOf = (db: D1Database, code: string) =>
  db.prepare("SELECT id, name, handle FROM accounts WHERE invite_code = ?1 OR id = (SELECT account_id FROM invites WHERE code = ?1)").bind(code).first<Person>();

/** Makes two people pals and settles anything still open between them. `created` is false when they already were. */
async function pairUp(c: Ctx, account: Account, pal: Person, code: string | null): Promise<Response> {
  const db = c.env.DB;
  const at = nowIso();
  const insert = "INSERT OR IGNORE INTO pals (account_id, pal_id, created_at) VALUES (?1, ?2, ?3)";
  const [first] = await db.batch([
    db.prepare(insert).bind(account.id, pal.id, at),
    db.prepare(insert).bind(pal.id, account.id, at),
    db.prepare("UPDATE invites SET joined_id = ?1 WHERE joined_id IS NULL AND (code = ?2 OR code = (SELECT code FROM requests WHERE from_id = ?3 AND to_id = ?1))").bind(account.id, code, pal.id),
    db.prepare("DELETE FROM requests WHERE (from_id = ?1 AND to_id = ?2) OR (from_id = ?2 AND to_id = ?1)").bind(account.id, pal.id),
    // They've answered it, so "wants to be your pal" is old news.
    db.prepare("DELETE FROM missed WHERE account_id = ?1 AND from_id = ?2 AND kind = 'pal'").bind(account.id, pal.id),
  ]);
  const created = (first.meta.changes ?? 0) > 0;
  if (created) notify(c, [pal.id], account.id, "pal", (line) => buildPalPush(account, "pal", line));
  return json({ pal: { id: pal.id, name: pal.name, handle: pal.handle, since: at }, created }, 201);
}

/**
 * Somebody opened an invite made for one person, and whoever made it hears so the first time. `openerId` is who, when
 * they're signed in: your own invite, a pal's and one across a block don't count. The website can't tell who it is.
 */
export async function inviteOpened(c: Parameters<typeof notify>[0], code: string, openerId: string | null = null): Promise<void> {
  const at = nowIso();
  let tries = 0;
  // The first try may have worked and only the answer got lost, so the next one takes its own mark for a yes.
  const opened = await again(() => c.env.DB.prepare(
    `UPDATE invites SET opened_at = ?1 WHERE code = ?2 AND (opened_at IS NULL OR (?4 > 0 AND opened_at = ?1)) AND (?3 IS NULL OR (account_id <> ?3
       AND NOT EXISTS (SELECT 1 FROM pals WHERE account_id = ?3 AND pal_id = invites.account_id)
       AND NOT EXISTS (SELECT 1 FROM blocks WHERE (account_id = ?3 AND blocked_id = invites.account_id) OR (account_id = invites.account_id AND blocked_id = ?3))))
     RETURNING code, account_id, joined_id`,
  ).bind(at, code.toLowerCase(), openerId, tries++).first<{ code: string; account_id: string; joined_id: string | null }>());
  // Whoever it was for may have joined some other way, and that was the bigger news. One that waits keeps who it's from, so it isn't said to be from whoever opened it.
  if (opened && !opened.joined_id) notify(c, [opened.account_id], opened.account_id, "opened", (line) => buildOpenedPush(opened.code, line));
}

/** Who an invite is from, so the app can say so before you accept. Only someone holding the code can ask. An app that says who's asking, or that nobody is signed in, has opened it. */
export async function getInvite(c: Ctx): Promise<Response> {
  await enforce(c.env.DB, [[LIMITS.palsPerIp, clientIp(c.request)]]);
  const from = await inviterOf(c.env.DB, decodeURIComponent(c.params[0]).toLowerCase());
  if (!from) throw new ApiError(404, "invite_not_found", "No pal has that invite code.");
  // Builds from before 30 December 2026 say neither, so they may be asking about their own.
  const signedIn = !!bearer(c.request);
  // Anyone may ask, so a sign-in that has ended is no reason to refuse.
  const asker = signedIn ? await authenticate(c).catch(() => null) : null;
  if (asker || (!signedIn && new URL(c.request.url).searchParams.has("signedOut"))) later(c, () => inviteOpened(c, decodeURIComponent(c.params[0]), asker?.id));
  // Any link of yours, so the app needn't know them all to keep from offering you yourself.
  return json({ from: { name: from.name, handle: from.handle }, ...(asker?.id === from.id && { yours: true }) });
}

/** A code for one person, so you can see when they join. `toHash` is the email it goes to, which only builds from before `/sent` say here. */
export async function createInvite(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  await enforce(c.env.DB, [[LIMITS.palsPerAccount, account.id]]);
  const body = await readJson(c.request);
  onlyKeys(body, ["toHash"]);
  let toHash = await invitedHash(c.env, body.toHash, "toHash");
  // Past the day's limit the link still works, and only the matching stops.
  if (toHash) await enforce(c.env.DB, [[LIMITS.invitesSentPerAccount, account.id]]).catch(() => (toHash = null));
  const code = randomFrom(INVITE_ALPHABET, 10);
  const at = nowIso();
  await c.env.DB.prepare("INSERT INTO invites (code, account_id, created_at, to_hash) VALUES (?1, ?2, ?3, ?4)").bind(code, account.id, at, toHash).run();
  return json({ invite: { code, at, openedAt: null, joinedId: null, here: false } }, 201);
}

/** The invite went out: to the number behind `toPhoneHash`, and `toHash` is their email. Whoever signs up with either finds it waiting. */
export async function inviteSent(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  await enforce(c.env.DB, [[LIMITS.invitesSentPerAccount, account.id]]);
  const body = await readJson(c.request);
  onlyKeys(body, ["toHash", "toPhoneHash"]);
  const [toHash, toPhoneHash] = [await invitedHash(c.env, body.toHash, "toHash"), await invitedHash(c.env, body.toPhoneHash, "toPhoneHash")];
  const code = decodeURIComponent(c.params[0]);
  // What an invite already says stays, so asking twice changes nothing and can't bring back a request somebody turned down.
  const { meta } = await c.env.DB.prepare(
    `UPDATE invites SET to_hash = COALESCE(to_hash, ?1), to_phone_hash = COALESCE(to_phone_hash, ?2)
     WHERE code = ?3 AND account_id = ?4 AND joined_id IS NULL AND ((?1 IS NOT NULL AND to_hash IS NULL) OR (?2 IS NOT NULL AND to_phone_hash IS NULL))`,
  ).bind(toHash, toPhoneHash, code, account.id).run();
  if (meta.changes > 0) await claimLateInvite(c, code, [toHash, toPhoneHash]);
  return json({ ok: true });
}

export async function cancelInvite(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  await c.env.DB.prepare("DELETE FROM invites WHERE code = ?1 AND account_id = ?2").bind(decodeURIComponent(c.params[0]), account.id).run();
  return json({ ok: true });
}

/** A new link for you. The old one stops working at once. */
export async function newInviteCode(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  await enforce(c.env.DB, [[LIMITS.palsPerAccount, account.id]]);
  account.invite_code = randomFrom(INVITE_ALPHABET, 8);
  await c.env.DB.prepare("UPDATE accounts SET invite_code = ?1 WHERE id = ?2").bind(account.invite_code, account.id).run();
  return json(await me(c, account));
}

export async function addPal(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const body = await readJson(c.request);
  const code = typeof body.inviteCode === "string" ? body.inviteCode.trim().toLowerCase() : "";
  if (!code) throw new ApiError(400, "invalid_invite_code", "inviteCode is required.");
  await enforce(c.env.DB, [
    [LIMITS.palsPerAccount, account.id],
    [LIMITS.palsPerIp, clientIp(c.request)],
  ]);
  const pal = await inviterOf(c.env.DB, code);
  if (pal?.id === account.id) throw new ApiError(400, "cannot_pal_self", "You can't be your own pal (we checked).");
  // A blocked pair reads as an unknown code, so nobody learns they were blocked.
  if (!pal || (await areBlocked(c.env.DB, account.id, pal.id))) throw new ApiError(404, "invite_not_found", "No pal has that invite code.");
  return pairUp(c, account, pal, code);
}

/** Asks someone by handle. They're pals only once they say yes, or at once if they had asked you. */
export async function askPal(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const body = await readJson(c.request);
  onlyKeys(body, ["handle"]);
  const handle = typeof body.handle === "string" ? body.handle.trim().replace(/^@/, "").toLowerCase() : "";
  const db = c.env.DB;
  await enforce(db, [
    [LIMITS.palsPerAccount, account.id],
    [LIMITS.palsPerIp, clientIp(c.request)],
  ]);
  const pal = await db.prepare("SELECT id, name, handle FROM accounts WHERE handle = ?1").bind(handle).first<Person>();
  if (!pal) throw new ApiError(404, "pal_not_found", "Nobody has that handle.");
  if (pal.id === account.id) throw new ApiError(400, "cannot_pal_self", "You can't be your own pal (we checked).");
  const blocked = await areBlocked(db, account.id, pal.id);
  const theyAsked = !blocked && (await db.prepare("SELECT 1 AS ok FROM requests WHERE from_id = ?1 AND to_id = ?2").bind(pal.id, account.id).first());
  if (theyAsked || (await areMutualPals(db, account.id, pal.id))) return pairUp(c, account, pal, null);
  // Blocked, or asked before and turned down: it looks the same as any other ask, here and in your list, and they hear nothing.
  const at = nowIso();
  const asked = await db.prepare("INSERT OR IGNORE INTO requests (from_id, to_id, created_at, declined_at) VALUES (?1, ?2, ?3, ?4)").bind(account.id, pal.id, at, blocked ? at : null).run();
  if (asked.meta.changes && !blocked) notify(c, [pal.id], account.id, "ask", (line) => buildPalPush(account, "ask", line));
  return json({ asked: { name: pal.name, handle: pal.handle } }, 202);
}

export async function acceptRequest(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const pal = await c.env.DB.prepare("SELECT a.id, a.name, a.handle FROM requests r JOIN accounts a ON a.id = r.from_id WHERE r.from_id = ?1 AND r.to_id = ?2")
    .bind(decodeURIComponent(c.params[0]), account.id)
    .first<Person>();
  if (!pal) throw new ApiError(404, "request_not_found", "They took that back.");
  return pairUp(c, account, pal, null);
}

/** Turns someone down. They aren't told, and asking again does nothing. */
export async function declineRequest(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const from = decodeURIComponent(c.params[0]);
  await c.env.DB.batch([
    c.env.DB.prepare("UPDATE requests SET declined_at = ?1 WHERE from_id = ?2 AND to_id = ?3").bind(nowIso(), from, account.id),
    c.env.DB.prepare("DELETE FROM missed WHERE account_id = ?1 AND from_id = ?2 AND kind = 'pal'").bind(account.id, from),
  ]);
  return json({ ok: true });
}

/**
 * Everything My Pals shows: your pals, who has asked you, the invites you made, who you asked in the last 30 days, and
 * who you might know. An invite is `here` once the person it went to has signed up but not said yes. A no looks
 * the same as no answer yet.
 */
export async function listPals(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const [fires, [pals, requests, invites, asked, suggestions]] = await Promise.all([streaks(c.env.DB, account.id).catch((error) => { console.error("streaks failed", error); return null; }), c.env.DB.batch<Record<string, unknown>>([
    c.env.DB.prepare(
      `SELECT a.id, a.name, a.handle, p.created_at AS since, p.muted FROM pals p JOIN accounts a ON a.id = p.pal_id
       WHERE p.account_id = ?1 ORDER BY a.name COLLATE NOCASE, a.handle`,
    ).bind(account.id),
    c.env.DB.prepare(
      `SELECT a.id, a.name, a.handle FROM requests r JOIN accounts a ON a.id = r.from_id
       WHERE r.to_id = ?1 AND r.declined_at IS NULL ORDER BY r.created_at DESC`,
    ).bind(account.id),
    c.env.DB.prepare(
      `SELECT code, created_at AS at, opened_at AS openedAt, joined_id AS joinedId,
         EXISTS (SELECT 1 FROM requests r WHERE r.from_id = ?1 AND r.code = invites.code) AS here
       FROM invites WHERE account_id = ?1 ORDER BY created_at DESC`,
    ).bind(account.id),
    c.env.DB.prepare(
      `SELECT a.id, a.name, a.handle, r.created_at AS since FROM requests r JOIN accounts a ON a.id = r.to_id
       WHERE r.from_id = ?1 AND r.code IS NULL AND r.created_at > ?2 ORDER BY r.created_at DESC`,
    ).bind(account.id, new Date(Date.now() - 30 * 86_400_000).toISOString()),
    suggestionsFor(c.env.DB, account.id),
  ])]);
  return json({
    pals: pals.results.map((pal) => ({ ...pal, muted: pal.muted === 1, ...(fires && (fires.get(pal.id as string) ?? { streak: 0, best: 0 })) })),
    requests: requests.results,
    invites: invites.results.map((invite) => ({ ...invite, here: invite.here === 1 })),
    asked: asked.results,
    suggestions: suggestions.results,
  });
}

/** Ends it both ways: no longer pals, and gone from each other's feeds. */
const partWays = (db: D1Database, a: string, b: string): D1PreparedStatement[] => [
  db.prepare("DELETE FROM pals WHERE (account_id = ?1 AND pal_id = ?2) OR (account_id = ?2 AND pal_id = ?1)").bind(a, b),
  db.prepare("DELETE FROM requests WHERE (from_id = ?1 AND to_id = ?2) OR (from_id = ?2 AND to_id = ?1)").bind(a, b),
  db.prepare("DELETE FROM missed WHERE (account_id = ?1 AND from_id = ?2) OR (account_id = ?2 AND from_id = ?1)").bind(a, b),
  db.prepare(
    `DELETE FROM late WHERE (account_id = ?1 AND drop_id IN (SELECT id FROM drops WHERE from_id = ?2))
       OR (account_id = ?2 AND drop_id IN (SELECT id FROM drops WHERE from_id = ?1))`,
  ).bind(a, b),
  db.prepare(
    `DELETE FROM drop_recipients WHERE (to_id = ?1 AND drop_id IN (SELECT id FROM drops WHERE from_id = ?2))
       OR (to_id = ?2 AND drop_id IN (SELECT id FROM drops WHERE from_id = ?1))`,
  ).bind(a, b),
];

/** Mutes a pal, or hears from them again. They aren't told. */
export async function patchPal(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const body = await readJson(c.request);
  onlyKeys(body, ["muted"]);
  if (typeof body.muted !== "boolean") throw new ApiError(400, "invalid_muted", "muted must be true or false.");
  const { meta } = await c.env.DB.prepare("UPDATE pals SET muted = ?1 WHERE account_id = ?2 AND pal_id = ?3")
    .bind(body.muted ? 1 : 0, account.id, decodeURIComponent(c.params[0])).run();
  if (!meta.changes) throw new ApiError(404, "not_a_pal", "You're not pals any more.");
  return json({ ok: true });
}

export async function removePal(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const palId = decodeURIComponent(c.params[0]);
  await c.env.DB.batch(partWays(c.env.DB, account.id, palId));
  later(c, () => part(c.env, account.id, palId));
  return json({ ok: true });
}

/**
 * Blocks someone: you stop being pals and can't be again. `report: true` also flags them for us to look at. Somebody in
 * your loo is known by their `seat`, as you may not know who they are. If it's a pal who didn't tell you they were going,
 * you stay pals and only never share a loo again: losing them from your list would say who it was. `drop` is the one whose
 * words are being reported, and `picture` the picture.
 */
export async function blockAccount(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const body = await readJson(c.request);
  onlyKeys(body, ["id", "loo", "seat", "report", "drop", "picture"]);
  const db = c.env.DB;
  const there = typeof body.seat === "number" ? await sittingAt(c.env, account.id, body.loo, body.seat) : null;
  const id = there?.id ?? body.id;
  const isSecret = there !== null && !there.named && (await db.prepare("SELECT 1 AS ok FROM pals WHERE account_id = ?1 AND pal_id = ?2").bind(account.id, id).first()) !== null;
  const known = there !== null || (typeof id === "string" && (await db.prepare(
    `SELECT 1 AS ok FROM pals WHERE account_id = ?1 AND pal_id = ?2
     UNION SELECT 1 FROM requests WHERE from_id = ?2 AND to_id = ?1`,
  ).bind(account.id, id).first()));
  if (!known) throw new ApiError(400, "not_a_pal", "You can only block a pal, someone who asked to be one, or somebody in your loo.");
  const at = nowIso();
  // What they've written to this pal lately, which may be what it's about. Read before they part.
  const { results } = await db.prepare(
    `SELECT d.id, d.at, d.words FROM drops d JOIN drop_recipients r ON r.drop_id = d.id
     WHERE d.from_id = ?1 AND r.to_id = ?2 AND d.words IS NOT NULL ORDER BY d.id = ?3 DESC, d.at DESC LIMIT 10`,
  ).bind(id, account.id, typeof body.drop === "string" ? body.drop : "").all<{ id: string; at: string; words: string }>();
  const wrote = there && !there.named ? "" : results.map((one) => `\n${one.id === body.drop ? "REPORTED  " : ""}${one.at}  ${one.words}`).join("");
  const drew = body.report !== true || (there && !there.named) ? [] : await picturesFrom(db, account.id, id as string, body.picture);
  await db.batch([
    db.prepare("INSERT OR REPLACE INTO blocks (account_id, blocked_id, created_at, reported_at) VALUES (?1, ?2, ?3, ?4)")
      .bind(account.id, id, at, body.report === true ? at : null),
    ...(isSecret ? [] : partWays(db, account.id, id as string)),
  ]);
  later(c, () => part(c.env, account.id, id as string));
  const { EMAIL, EMAIL_FROM } = c.env;
  if (body.report === true && EMAIL && EMAIL_FROM) {
    later(c, () => EMAIL.send({
      from: { email: EMAIL_FROM, name: "Poopalz" }, to: EMAIL_FROM, subject: "Somebody was reported",
      text: `Account ${account.id} reported account ${id} at ${at}. Look at their name and handle within a day.${wrote && `\n\nThe last things they wrote to them:${wrote}`}${drew.length ? `\n\nThe last pictures they sent them are attached${drew[0].id === body.picture ? ", the reported one first" : ""}.` : ""}${body.picture && drew[0]?.id !== body.picture ? "\n\nThe reported picture had already gone." : ""}`,
      attachments: drew.map(({ png }, i) => ({ disposition: "attachment", filename: `${i + 1}.png`, type: "image/png", content: png })),
    }));
  }
  return json({ ok: true }, 201);
}
