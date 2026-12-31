import type { Env } from "./env";
import { ApiError, nowIso, sha256Hex } from "./http";
import { ideasIds } from "./ideas";
import { addOne } from "./telemetry";
import { again, buildReactionPush, inTime, NEWS, patience, pauses, pushConfigured, sendPush, type Answer, type Device, type News, type PushMessage } from "./push";

export interface Account {
  id: string;
  name: string;
  handle: string;
  invite_code: string;
  poo_count: number;
  findable: number;
}

export interface Ctx {
  request: Request;
  env: Env;
  exec: ExecutionContext;
  url: URL;
  params: string[];
}

/** The token a request carries, or null when it carries none. */
export function bearer(request: Request): string | null {
  return /^Bearer\s+([A-Za-z0-9_-]{20,})$/.exec((request.headers.get("authorization") ?? "").trim())?.[1] ?? null;
}

export async function authenticate(c: Ctx): Promise<Account> {
  const token = bearer(c.request);
  if (!token) throw new ApiError(401, "unauthorized", "Missing or malformed bearer token.");
  const account = await c.env.DB.prepare(
    `SELECT id, name, handle, invite_code, poo_count, findable FROM accounts
     WHERE token_hash = ?1 OR id = (SELECT account_id FROM sessions WHERE token_hash = ?1)`,
  )
    .bind(await sha256Hex(token))
    .first<Account>();
  if (!account) throw new ApiError(401, "unauthorized", "Unknown token.");
  return account;
}

const MISSED_FOR_MS = 2 * 86_400_000;
/** "See if they're still in there" is no use to them long after the pal has left. */
const LATE_NEWS_FOR_MS = 3_600_000;

/** Something `from` did, and who still has to hear. It's plain data, so `Unsent` can keep it while the database is down. */
export interface Note {
  id: string;
  to: string[];
  from: string;
  /** Null for a drop, which says the same to everybody. */
  news: News | null;
  /** What it says in each of its lines. */
  messages: PushMessage[];
  /** When it happened, which for a poo sent late was a while ago. */
  at: string;
}

/**
 * Tells people about something `from` did, after the response. Leaves out anyone who muted them. When it reaches none
 * of someone's phones, such as before they allow notifications, it's kept for `sendMissed`. When the database can't say
 * whose phones to tell, `Unsent` has it until it can.
 */
export function notify(c: Pick<Ctx, "env"> & Later, to: string[], from: string, news: News | null, build: (line: number) => PushMessage, at = nowIso()): void {
  if (!pushConfigured(c.env)) return;
  // The same id every time it's tried: Apple or Google may have taken a try whose answer got lost, and the next takes its place.
  const collapseId = crypto.randomUUID();
  const messages = (news ? NEWS[news] : [null]).map((_, line) => ({ collapseId, ...build(line) }));
  const note: Note = { id: crypto.randomUUID(), to, from, news, messages, at };
  later(c, async () => {
    // Cloudflare stops this after 30 seconds, and `tell` leaves some of them.
    const until = Date.now() + pauses.patience + 5000;
    try {
      await tell(c, note);
    } catch (err) {
      // Company is only news while they're there, and what a late pal leaves waits by itself.
      if (news === "company" || news === "late") throw err;
      console.error("could not look up who to tell", err);
      await keepUnsent(c.env, note, until);
    }
  });
}

/** Leaves it with `Unsent`, however many goes that takes before `until`. */
async function keepUnsent(env: Env, note: Note, until: number): Promise<void> {
  for (;;) {
    try {
      return await inTime(until, () => env.UNSENT.getByName(note.from).keep(note));
    } catch (err) {
      if (Date.now() + 1000 > until) throw err;
      console.error("could not keep it for later", err);
      await new Promise((done) => setTimeout(done, 1000));
    }
  }
}

/**
 * Tells everybody it's for, and keeps what none of someone's phones took. It throws only before anything is sent, so
 * then it's safe to do again. `late`: `Unsent` has had it since, and is given back whoever still has to hear, so anybody it's no longer for is left out, and it's given up on and counted once it's too old.
 */
export async function tell(c: Pick<Ctx, "env"> & Later, note: Note, late = false): Promise<string[]> {
  const db = c.env.DB;
  const until = patience();
  const { from, news, at } = note;
  const to = JSON.stringify(note.to);
  const lookUp = (also = "") => `SELECT t.value AS account_id, d.apns_token, d.environment, d.keys${also} FROM json_each(?1) t LEFT JOIN devices d ON d.account_id = t.value
    WHERE t.value NOT IN (SELECT account_id FROM pals WHERE pal_id = ?2 AND muted = 1)`;
  const { dropId = null, type = null, invite = null } = note.messages[0].payload;
  const { results } = await inTime(until, () => again(async () => {
    if (!late) return db.prepare(lookUp()).bind(to, from).all<Phone & Partial<Since>>();
    const [, found] = await db.batch<Phone & Since>([
      // Keeping it may have worked last time and only the answer got lost. It's told from here now, so it mustn't wait there too.
      db.prepare("DELETE FROM missed WHERE from_id = ?2 AND json_extract(payload, '$.collapseId') = ?3 AND created_at = ?4 AND account_id IN (SELECT value FROM json_each(?1))")
        .bind(to, from, note.messages[0].collapseId, at),
      db.prepare(`${lookUp(`, (SELECT words FROM drops WHERE id = ?4) AS words, (SELECT name FROM accounts WHERE id = ?2) AS name,
        (SELECT emoji FROM reactions WHERE drop_id = ?4 AND from_id = ?2) AS emoji, (SELECT picture FROM reactions WHERE drop_id = ?4 AND from_id = ?2) AS picture`)} AND ${STILL_NEWS}`)
        .bind(to, from, news ?? "drop", dropId ?? invite, at, type),
    ]);
    return found;
  }, until));
  const phones = Map.groupBy(results, (row) => row.account_id);
  if (late && at <= missedSince()) {
    // Whoever they were taken back from never heard, so they're news again if they're shown again.
    if (news === "details") await inTime(until, () => again(() => db.prepare("UPDATE drop_recipients SET details_told = 0 WHERE drop_id = ?2 AND details IS NULL AND to_id IN (SELECT value FROM json_each(?1))").bind(to, dropId).run(), until));
    if (phones.size > 0) await addOne(db, "missed_too_old", "api", phones.size);
    return [];
  }
  const line = news ? await inTime(until, () => again(() => nextLines(db, [...phones.keys()], news), until)) : new Map<string, number>();
  let shownAgain: string[] = [];
  if (late && news === "details") {
    // Taken back before they heard, so they're news again if they're shown again. Whoever was shown them again since the lookup wasn't told of it, so they wait for the next go.
    const gone = JSON.stringify(note.to.filter((id) => !phones.has(id)));
    const [, found] = await inTime(until, () => again(() => db.batch<Phone>([
      db.prepare("UPDATE drop_recipients SET details_told = 0 WHERE drop_id = ?2 AND details IS NULL AND to_id IN (SELECT value FROM json_each(?1))").bind(gone, dropId),
      db.prepare(`${lookUp()} AND ${STILL_NEWS}`).bind(gone, from, news, dropId, at, type),
    ]), until));
    shownAgain = [...new Set(found.results.map((row) => row.account_id))];
  }
  const left = await Promise.all([...Map.groupBy(phones.keys(), (id) => line.get(id) ?? 0)].map(async ([n, ids]) => {
    const message = late ? asItIsNow(note.messages[n], n, news, results[0] as Since) : note.messages[n];
    const devices = ids.flatMap((id) => phones.get(id)!).filter((r): r is Phone & Device => r.apns_token !== null);
    const answers = await sendPush(c.env, devices, { ...message, staleAt: Date.parse(at) + (news === "late" ? LATE_NEWS_FOR_MS : MISSED_FOR_MS) }, until).catch((err) => {
      console.error("could not send it", err);
      return new Map<string, Answer>();
    });
    const told = new Set(devices.filter((r) => answers.get(r.apns_token) === "reached").map((r) => r.account_id));
    if (told.size > 0) for (const what of message.counts) later(c, () => addOne(db, `pushed_${what}`, "api", told.size));
    const missed = ids.filter((id) => !told.has(id));
    if (news === "company" || news === "late") return [];
    const count = (who: string[]) => {
      for (const [end, all] of Map.groupBy(who, (id) => howItWent(phones.get(id)!.map((row) => answers.get(row.apns_token ?? ""))))) {
        later(c, () => addOne(db, `told_${end}`, "api", all.length));
      }
    };
    count([...told]);
    if (missed.length === 0) return [];
    try {
      await again(() => db
        .prepare(
          `INSERT INTO missed (account_id, from_id, kind, payload, created_at) SELECT value, ?2, ?3, ?4, ?5 FROM json_each(?1) WHERE true
           ON CONFLICT DO UPDATE SET payload = excluded.payload, created_at = excluded.created_at WHERE excluded.created_at >= created_at`,
        )
        // Each invite has a place of its own, so hearing it was opened never costs you what else they did, or another one.
        .bind(JSON.stringify(missed), from, invite ? `invite ${invite}` : message.payload.kind, JSON.stringify({ ...message.payload, collapseId: message.collapseId, kept: {
          // A reaction may have become a picture, or stopped being one, and what it's counted as says which.
          news: news ? message.counts[0] as News : null, line: n, theirs: message.theirs, streak: message.streak,
        } satisfies Kept }), at)
        .run());
    } catch (err) {
      console.error("could not keep what was missed", err);
      // `Unsent` still has it, so they count when that's done with them.
      if (late) return missed;
    }
    count(missed);
    return [];
  }));
  return [...shownAgain, ...left.flat()];
}

interface Phone extends Pick<Device, "environment" | "keys"> { account_id: string; apns_token: string | null }
/** How things are now: the words their poo has, and what they react with. */
interface Since { words: string | null; emoji: string | null; picture: string | null; name: string }

/** The same push, without words that have changed or gone, and with what they've changed their reaction to. */
function asItIsNow(message: PushMessage, line: number, news: News | null, { words, emoji, picture, name }: Since): PushMessage {
  const { payload, theirs } = message;
  if (theirs && words !== theirs.words) return { ...message, payload: { ...payload, aps: { ...(payload.aps as object), alert: theirs.without } } };
  const kind = picture ? "picture" : "reaction";
  if (payload.kind !== "reaction" || !emoji || (emoji === payload.emoji && kind === news)) return message;
  return { ...message, ...buildReactionPush(name, emoji, payload.dropId as string, kind, line, message.streak) };
}

/**
 * Whether something kept a while is still for `to`. Parting takes away what they were told of each other's poos, so pals
 * who part and pair up again don't hear of anything from before. Signing in can move `from` to another account, and
 * then who muted them can't be told from here. Each of these is SQL: `at` is when it happened, and `type` what kind of
 * poo it says. An opened invite has its code where the others have a poo.
 */
const stillNews = ({ to, from, news, dropId, at, type }: Record<"to" | "from" | "news" | "dropId" | "at" | "type", string>) => `(EXISTS (SELECT 1 FROM accounts WHERE id = ${from}) AND CASE ${news}
  WHEN 'ask' THEN EXISTS (SELECT 1 FROM requests WHERE from_id = ${from} AND to_id = ${to} AND declined_at IS NULL AND created_at <= ${at})
  WHEN 'signup' THEN EXISTS (SELECT 1 FROM requests WHERE from_id = ${to} AND to_id = ${from} AND declined_at IS NULL AND created_at <= ${at})
  WHEN 'opened' THEN EXISTS (SELECT 1 FROM invites WHERE code = ${dropId} AND account_id = ${to} AND joined_id IS NULL)
  WHEN 'pal' THEN EXISTS (SELECT 1 FROM pals WHERE account_id = ${to} AND pal_id = ${from} AND created_at <= ${at})
  WHEN 'details' THEN EXISTS (SELECT 1 FROM drop_recipients WHERE drop_id = ${dropId} AND to_id = ${to} AND details IS NOT NULL)
  WHEN 'drop' THEN EXISTS (SELECT 1 FROM drop_recipients r JOIN drops d ON d.id = r.drop_id WHERE d.id = ${dropId} AND r.to_id = ${to}
    -- Whoever answered a 🚨 has been told how it ended, and sometimes so has everybody.
    AND (d.type = ${type} OR NOT (d.landed_to_all OR EXISTS (SELECT 1 FROM answers WHERE drop_id = d.id AND account_id = ${to}))))
  -- Taken back and done again, it's the later one that's news.
  ELSE EXISTS (SELECT 1 FROM drop_recipients WHERE drop_id = ${dropId} AND to_id = ${from}) AND EXISTS (SELECT 1 FROM reactions WHERE drop_id = ${dropId} AND from_id = ${from} AND at <= ${at}) END)`;

const STILL_NEWS = stillNews({ to: "t.value", from: "?2", news: "?3", dropId: "?4", at: "?5", type: "?6" });

const missedIs = (news: string) => stillNews({
  to: "m.account_id", from: "m.from_id", news, dropId: "COALESCE(json_extract(m.payload, '$.dropId'), json_extract(m.payload, '$.invite'))", at: "m.created_at", type: "json_extract(m.payload, '$.type')",
});
/** The same for a row `m` of `missed`. Rows from before 30 December 2026 don't say if a `pal` is an ask, a sign-up or a yes, so any of them will do. */
const MISSED_IS_NEWS = `(${missedIs("COALESCE(json_extract(m.payload, '$.kept.news'), m.kind)")}
  OR (m.kind = 'pal' AND json_type(m.payload, '$.kept') IS NULL AND (${missedIs("'ask'")} OR ${missedIs("'signup'")})))`;

/** How telling one person went, over all their phones: the best of them, and a fault before a phone that's gone. */
function howItWent(answers: Array<Answer | undefined>): Exclude<Answer, "gone"> | "no_phone" {
  return (["reached", "refused", "no_answer"] as const).find((one) => answers.includes(one)) ?? "no_phone";
}

/** The line each of these people gets: the one after what they had last time. */
async function nextLines(db: D1Database, to: string[], kind: News): Promise<Map<string, number>> {
  const { results } = await db
    .prepare(
      `INSERT INTO said (account_id, kind, line) SELECT id, ?2, 0 FROM accounts WHERE id IN (SELECT value FROM json_each(?1))
       ON CONFLICT DO UPDATE SET line = (line + 1) % ?3 RETURNING account_id, line`,
    )
    .bind(JSON.stringify(to), kind, NEWS[kind].length)
    .all<{ account_id: string; line: number }>();
  return new Map(results.map((row) => [row.account_id, row.line]));
}

interface Missed { from_id: string; kind: string; payload: string; created_at: string }
/** What's saved in a missed push's payload to say it as it is by then. It's taken out before it goes. */
interface Kept extends Pick<PushMessage, "theirs" | "streak"> { news: News | null; line: number }

/** A phone can get pushes now: sends it the newest three things it missed, oldest first, and forgets the rest. Opened invites only get the room that's left. What doesn't go is kept. */
export async function sendMissed(env: Env, accountId: string, device: Device): Promise<void> {
  if (!pushConfigured(env, device)) return;
  const until = patience();
  await forgetOld(env.DB, accountId);
  // Not from somebody they've muted since, or about what's over by now.
  const fresh = `SELECT rowid FROM missed m WHERE account_id = ?1 AND created_at > ?2
     AND NOT EXISTS (SELECT 1 FROM pals WHERE account_id = ?1 AND pal_id = m.from_id AND muted = 1)
     AND ${MISSED_IS_NEWS}
     ORDER BY kind LIKE 'invite %', created_at DESC LIMIT 3`;
  const [, left] = await env.DB.batch<Missed & Since>([
    env.DB.prepare(`DELETE FROM missed WHERE account_id = ?1 AND rowid NOT IN (${fresh})`).bind(accountId, missedSince()),
    env.DB.prepare(
      `SELECT m.from_id, m.kind, m.payload, m.created_at, a.name, d.words, r.emoji, r.picture FROM missed m JOIN accounts a ON a.id = m.from_id
       LEFT JOIN drops d ON d.id = json_extract(m.payload, '$.dropId') LEFT JOIN reactions r ON r.drop_id = d.id AND r.from_id = m.from_id
       WHERE m.account_id = ?1 ORDER BY m.created_at`,
    ).bind(accountId),
  ]);
  for (const row of left.results) {
    // One at a time, so being cut off loses no more than the one on its way. Whoever deletes it sends it.
    const taken = await env.DB.prepare("DELETE FROM missed WHERE account_id = ?1 AND from_id = ?2 AND kind = ?3 AND created_at = ?4")
      .bind(accountId, row.from_id, row.kind, row.created_at).run();
    if (taken.meta.changes === 0) continue;
    const { collapseId, kept, ...payload } = JSON.parse(row.payload) as Record<string, unknown> & { collapseId?: string; kept?: Kept };
    const was: PushMessage = { payload, collapseId, theirs: kept?.theirs, streak: kept?.streak, counts: [] };
    const message = kept ? asItIsNow(was, kept.line, kept.news, row) : was;
    const answers = await sendPush(env, [device], { ...message, staleAt: Date.parse(row.created_at) + MISSED_FOR_MS }, until);
    const how = answers.get(device.apns_token);
    if (how === "reached") continue;
    // Something newer from them may have been missed meanwhile, and that one stays.
    await again(() => env.DB
      .prepare("INSERT OR IGNORE INTO missed (account_id, from_id, kind, payload, created_at) VALUES (?1, ?2, ?3, ?4, ?5)")
      .bind(accountId, row.from_id, row.kind, row.payload, row.created_at).run());
    // Refused may be only this one, so the next gets its go.
    if (how !== "refused") return;
  }
}

/** What happened by then is too old to be news. */
const missedSince = () => new Date(Date.now() - MISSED_FOR_MS).toISOString();

/** Gives up on what's too old to be news, one person's or everybody's, and counts it. */
export async function forgetOld(db: D1Database, accountId: string | null = null): Promise<void> {
  const { meta } = await db.prepare("DELETE FROM missed WHERE created_at <= ?1 AND (?2 IS NULL OR account_id = ?2)").bind(missedSince(), accountId).run();
  if (meta.changes > 0) await addOne(db, "missed_too_old", "api", meta.changes).catch((err) => console.error("could not count what got too old", err));
}

/** What `later` needs: a request, or a Durable Object. */
interface Later { exec: Pick<ExecutionContext, "waitUntil"> }

/** Finishes work after the response, such as a push. When it fails, the request still succeeds. */
export function later(c: Later, work: () => Promise<unknown>): void {
  c.exec.waitUntil(work().catch((err) => console.error("later failed", err)));
}

export async function me(c: Ctx, account: Account) {
  const db = c.env.DB;
  const pals = await db.prepare("SELECT COUNT(*) AS n FROM pals WHERE account_id = ?1").bind(account.id).first<{ n: number }>();
  const identities = await db.prepare("SELECT kind FROM identities WHERE account_id = ?1 ORDER BY kind").bind(account.id).all<{ kind: string }>();
  const signIns = identities.results.map((row) => row.kind);
  // Turned on in an older build, it's kept without your number: one hash fewer than you have ways to be found.
  const kept = account.findable === 1 && signIns.includes("phone")
    ? await db.prepare("SELECT COUNT(*) AS n FROM findable_emails WHERE account_id = ?1").bind(account.id).first<number>("n") : 0;
  return {
    id: account.id,
    name: account.name,
    handle: account.handle,
    inviteCode: account.invite_code,
    pooCount: account.poo_count,
    palCount: pals?.n ?? 0,
    findable: account.findable === 1,
    byPhone: !!kept && kept === signIns.filter((kind) => kind === "email" || kind === "phone").length,
    signIns,
    ...await ideasIds(db, account.id),
  };
}
