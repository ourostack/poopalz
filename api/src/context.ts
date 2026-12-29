import type { Env } from "./env";
import { ApiError, nowIso, sha256Hex } from "./http";
import { addOne } from "./telemetry";
import { again, inTime, NEWS, patience, pauses, pushConfigured, sendPush, type Answer, type Device, type News, type PushMessage } from "./push";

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

/** Something `from` did, and who still has to hear. It's plain data, so `Unsent` can keep it while the database is down. */
export interface Note {
  id: string;
  to: string[];
  from: string;
  /** Null for a drop, which says the same to everybody. */
  news: News | null;
  /** What it says in each of its lines. With only one, that's what everybody gets. */
  messages: PushMessage[];
  /** When it happened, which for a poo sent late was a while ago. */
  at: string;
}

/**
 * Tells people about something `from` did, after the response. Leaves out anyone who muted them. When it reaches none
 * of someone's phones, such as before they allow notifications, it's kept for `sendMissed`. When the database can't say
 * whose phones to tell, or can't keep what was missed, `Unsent` has it until it can.
 */
export function notify(c: Ctx, to: string[], from: string, news: News | null, build: (line: number) => PushMessage, at = nowIso()): void {
  if (!pushConfigured(c.env)) return;
  // The same id every time it's tried: Apple may have taken a try whose answer got lost, and the next takes its place.
  const collapseId = crypto.randomUUID();
  const messages = (news ? NEWS[news] : [null]).map((_, line) => ({ collapseId, ...build(line) }));
  const note: Note = { id: crypto.randomUUID(), to, from, news, messages, at };
  later(c, async () => {
    // Cloudflare stops this after 30 seconds, and `tell` leaves some of them.
    const until = Date.now() + pauses.patience + 5000;
    const left = await tell(c, note).catch((err) => {
      console.error("could not look up who to tell", err);
      return [note];
    });
    // Company is only news while they're there.
    if (left.length === 0 || news === "company") return;
    for (;;) {
      try {
        return await inTime(until, () => c.env.UNSENT.getByName(from).keep(left));
      } catch (err) {
        if (Date.now() + 1000 > until) throw err;
        console.error("could not keep it for later", err);
        await new Promise((done) => setTimeout(done, 1000));
      }
    }
  });
}

/**
 * One go at telling people. Gives back what's left of it: whoever wasn't reached and couldn't be saved as missed. It
 * throws only before anything is sent. `late`: `Unsent` has had it since, so anybody it's no longer for is left out,
 * and it's given up on and counted once it's too old.
 */
export async function tell(c: Pick<Ctx, "env"> & Later, note: Note, late = false): Promise<Note[]> {
  const db = c.env.DB;
  const until = patience();
  const { from, news, at } = note;
  const to = JSON.stringify(note.to);
  const { theirWords = false, payload: { kind, dropId = null, type = null } } = note.messages[0];
  const lookUp = `SELECT t.value AS account_id, d.apns_token, d.environment FROM json_each(?1) t LEFT JOIN devices d ON d.account_id = t.value
    WHERE t.value NOT IN (SELECT account_id FROM pals WHERE pal_id = ?2 AND muted = 1)`;
  const { results } = await inTime(until, () => again(async () => {
    if (!late) return db.prepare(lookUp).bind(to, from).all<Phone>();
    // Saving it as missed may have worked and only the answer got lost. It's told from here now, so it mustn't wait there too.
    // Details taken back before they heard are news again if they're shown again.
    const [, , found] = await db.batch<Phone>([
      db.prepare("DELETE FROM missed WHERE account_id IN (SELECT value FROM json_each(?1)) AND from_id = ?2 AND kind = ?3 AND created_at = ?4").bind(to, from, kind, at),
      db.prepare("UPDATE drop_recipients SET details_told = 0 WHERE ?3 = 'details' AND drop_id = ?2 AND details IS NULL AND to_id IN (SELECT value FROM json_each(?1))").bind(to, dropId, news),
      db.prepare(`${lookUp} AND ${STILL_NEWS}`).bind(to, from, news ?? "drop", dropId, at, theirWords ? 1 : 0, type),
    ]);
    return found;
  }, until));
  const phones = Map.groupBy(results, (row) => row.account_id);
  if (late && at <= missedSince()) {
    if (phones.size > 0) await addOne(db, "missed_too_old", "api", phones.size);
    return [];
  }
  const line = news && note.messages.length > 1
    ? await inTime(until, () => again(() => nextLines(db, [...phones.keys()], news, note.messages.length), until))
    : new Map<string, number>();
  const left = await Promise.all([...Map.groupBy(phones.keys(), (id) => line.get(id) ?? 0)].map(async ([n, ids]): Promise<Note[]> => {
    const message = { ...note.messages[n], staleAt: Date.parse(at) + MISSED_FOR_MS };
    const devices = ids.flatMap((id) => phones.get(id)!).filter((r): r is Phone & Device => r.apns_token !== null);
    const answers = await sendPush(c.env, devices, message, until);
    const told = new Set(devices.filter((r) => answers.get(r.apns_token) === "reached").map((r) => r.account_id));
    if (told.size > 0) for (const what of message.counts) later(c, () => addOne(db, `pushed_${what}`, "api", told.size));
    if (kind === "company") return [];
    const count = (who: string[]) => {
      for (const [end, all] of Map.groupBy(who, (id) => howItWent(phones.get(id)!.map((row) => answers.get(row.apns_token ?? ""))))) {
        later(c, () => addOne(db, `told_${end}`, "api", all.length));
      }
    };
    count([...told]);
    const missed = ids.filter((id) => !told.has(id));
    if (missed.length === 0) return [];
    const saveBy = until + 2000;
    try {
      await inTime(saveBy, () => again(() => db
        .prepare(
          `INSERT INTO missed (account_id, from_id, kind, payload, created_at) SELECT value, ?2, ?3, ?4, ?5 FROM json_each(?1) WHERE true
           ON CONFLICT DO UPDATE SET payload = excluded.payload, created_at = excluded.created_at WHERE excluded.created_at >= created_at`,
        )
        .bind(JSON.stringify(missed), from, kind, JSON.stringify({ ...message.payload, collapseId: message.collapseId }), at)
        .run(), saveBy));
    } catch (err) {
      console.error("could not keep what was missed", err);
      return [{ ...note, id: crypto.randomUUID(), to: missed, messages: [note.messages[n]] }];
    }
    count(missed);
    return [];
  }));
  return left.flat();
}

interface Phone { account_id: string; apns_token: string | null; environment: Device["environment"] }

/**
 * Whether something kept a while is still for them. Parting takes away what they were told of each other's poos, so pals
 * who part and pair up again don't hear of anything from before. ?3 is what it is, ?4 its drop, ?5 when it happened, ?6
 * whether it's in the sender's own words, and ?7 what kind of poo it says.
 */
const STILL_NEWS = `CASE ?3
  WHEN 'ask' THEN EXISTS (SELECT 1 FROM requests WHERE from_id = ?2 AND to_id = t.value AND declined_at IS NULL AND created_at <= ?5)
  WHEN 'signup' THEN EXISTS (SELECT 1 FROM requests WHERE from_id = t.value AND to_id = ?2 AND declined_at IS NULL AND created_at <= ?5)
  WHEN 'pal' THEN EXISTS (SELECT 1 FROM pals WHERE account_id = t.value AND pal_id = ?2 AND created_at <= ?5)
  WHEN 'details' THEN EXISTS (SELECT 1 FROM drop_recipients WHERE drop_id = ?4 AND to_id = t.value AND details IS NOT NULL)
  WHEN 'drop' THEN EXISTS (SELECT 1 FROM drop_recipients r JOIN drops d ON d.id = r.drop_id WHERE d.id = ?4 AND r.to_id = t.value
    AND (?6 = 0 OR d.words IS NOT NULL)
    -- Whoever answered a 🚨 has been told how it ended.
    AND (d.type = ?7 OR NOT EXISTS (SELECT 1 FROM answers WHERE drop_id = d.id AND account_id = t.value)))
  ELSE EXISTS (SELECT 1 FROM drop_recipients WHERE drop_id = ?4 AND to_id = ?2) END`;

/** How telling one person went, over all their phones: the best of them, and a fault before a phone that's gone. */
function howItWent(answers: Array<Answer | undefined>): Exclude<Answer, "gone"> | "no_phone" {
  return (["reached", "refused", "no_answer"] as const).find((one) => answers.includes(one)) ?? "no_phone";
}

/** The line each of these people gets: the one after what they had last time. */
async function nextLines(db: D1Database, to: string[], kind: News, lines: number): Promise<Map<string, number>> {
  const { results } = await db
    .prepare(
      `INSERT INTO said (account_id, kind, line) SELECT id, ?2, 0 FROM accounts WHERE id IN (SELECT value FROM json_each(?1))
       ON CONFLICT DO UPDATE SET line = (line + 1) % ?3 RETURNING account_id, line`,
    )
    .bind(JSON.stringify(to), kind, lines)
    .all<{ account_id: string; line: number }>();
  return new Map(results.map((row) => [row.account_id, row.line]));
}

interface Missed { from_id: string; kind: string; payload: string; created_at: string }

/** A phone can get pushes now: sends it the newest three things it missed, oldest first, and forgets the rest. What doesn't go is kept. */
export async function sendMissed(env: Env, accountId: string, device: Device): Promise<void> {
  if (!pushConfigured(env)) return;
  const until = patience();
  await forgetOld(env.DB, accountId);
  // Not from somebody they've muted since, or about details that have been taken back.
  const fresh = `SELECT rowid FROM missed m WHERE account_id = ?1 AND created_at > ?2
     AND NOT EXISTS (SELECT 1 FROM pals WHERE account_id = ?1 AND pal_id = m.from_id AND muted = 1)
     AND (kind <> 'details' OR EXISTS (SELECT 1 FROM drop_recipients WHERE drop_id = json_extract(m.payload, '$.dropId') AND to_id = ?1 AND details IS NOT NULL))
     ORDER BY created_at DESC LIMIT 3`;
  const [, kept] = await env.DB.batch<Missed>([
    env.DB.prepare(`DELETE FROM missed WHERE account_id = ?1 AND rowid NOT IN (${fresh})`).bind(accountId, missedSince()),
    env.DB.prepare("SELECT from_id, kind, payload, created_at FROM missed WHERE account_id = ?1 ORDER BY created_at").bind(accountId),
  ]);
  for (const row of kept.results) {
    // One at a time, so being cut off loses no more than the one on its way. Whoever deletes it sends it.
    const taken = await env.DB.prepare("DELETE FROM missed WHERE account_id = ?1 AND from_id = ?2 AND kind = ?3 AND created_at = ?4")
      .bind(accountId, row.from_id, row.kind, row.created_at).run();
    if (taken.meta.changes === 0) continue;
    const { collapseId, ...payload } = JSON.parse(row.payload);
    // `Unsent` has it too if the answer to saving it got lost.
    await inTime(Date.now() + 2000, () => env.UNSENT.getByName(row.from_id).forget(accountId, row.kind, row.created_at)).catch((err) => console.error("could not say it's told", err));
    const answers = await sendPush(env, [device], { payload, collapseId, staleAt: Date.parse(row.created_at) + MISSED_FOR_MS, counts: [] }, until);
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
    byPhone: !!kept && kept === signIns.filter((kind) => kind !== "apple").length,
    signIns,
  };
}
