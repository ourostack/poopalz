import type { Env } from "./env";
import { ApiError, nowIso, sha256Hex } from "./http";
import { addOne } from "./telemetry";
import { again, linesIn, patience, pushConfigured, sendPush, type Answer, type Device, type Lines, type PushMessage } from "./push";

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

/**
 * Tells people about something `from` did, after the response. Leaves out anyone who muted them. When it reaches none
 * of someone's phones, such as before they allow notifications, it's kept for `sendMissed`. `lines` is null for
 * somebody's own words. `at` is when it happened, which for a poo sent late was a while ago.
 */
export function notify(c: Ctx, to: string[], from: string, lines: Lines | null, build: (line: number) => PushMessage, at = nowIso()): void {
  if (!pushConfigured(c.env)) return;
  const db = c.env.DB;
  later(c, async () => {
    const until = patience();
    const { results } = await again(() => db
      .prepare(
        `SELECT t.value AS account_id, d.apns_token, d.environment FROM json_each(?1) t LEFT JOIN devices d ON d.account_id = t.value
         WHERE t.value NOT IN (SELECT account_id FROM pals WHERE pal_id = ?2 AND muted = 1)`,
      )
      .bind(JSON.stringify(to), from)
      .all<{ account_id: string; apns_token: string | null; environment: Device["environment"] }>(), until);
    const phones = Map.groupBy(results, (row) => row.account_id);
    const line = lines ? await again(() => nextLines(db, [...phones.keys()], lines), until) : new Map<string, number>();
    await Promise.all([...Map.groupBy(phones.keys(), (id) => line.get(id) ?? 0)].map(async ([n, ids]) => {
      const built = build(n);
      // Kept with it if it's missed: Apple or Google may have taken a try whose answer got lost, and the catch-up takes its place.
      const message = { ...built, collapseId: built.collapseId ?? crypto.randomUUID(), staleAt: Date.parse(at) + MISSED_FOR_MS };
      const devices = ids.flatMap((id) => phones.get(id)!).filter((r): r is typeof r & Device => r.apns_token !== null);
      const answers = await sendPush(c.env, devices, message, until);
      const told = new Set(devices.filter((r) => answers.get(r.apns_token) === "reached").map((r) => r.account_id));
      if (told.size > 0) for (const what of message.counts) later(c, () => addOne(db, `pushed_${what}`, "api", told.size));
      const missed = ids.filter((id) => !told.has(id));
      // Company is only news while they're there.
      if (message.payload.kind === "company") return;
      for (const [end, who] of Map.groupBy(ids, (id) => howItWent(phones.get(id)!.map((row) => answers.get(row.apns_token ?? ""))))) {
        later(c, () => addOne(db, `told_${end}`, "api", who.length));
      }
      if (missed.length === 0) return;
      await again(() => db
        .prepare(
          `INSERT INTO missed (account_id, from_id, kind, payload, created_at) SELECT value, ?2, ?3, ?4, ?5 FROM json_each(?1) WHERE true
           ON CONFLICT DO UPDATE SET payload = excluded.payload, created_at = excluded.created_at WHERE excluded.created_at >= created_at`,
        )
        .bind(JSON.stringify(missed), from, message.payload.kind, JSON.stringify({ ...message.payload, collapseId: message.collapseId }), at)
        .run());
    }));
  });
}

/** How telling one person went, over all their phones: the best of them, and a fault before a phone that's gone. */
function howItWent(answers: Array<Answer | undefined>): Exclude<Answer, "gone"> | "no_phone" {
  return (["reached", "refused", "no_answer"] as const).find((one) => answers.includes(one)) ?? "no_phone";
}

/**
 * The line each of these people gets, never the one they had last time: the one the sender saw or, when that would be a
 * repeat or they saw none, the next in the list.
 */
async function nextLines(db: D1Database, to: string[], { kind, line }: Lines): Promise<Map<string, number>> {
  const count = linesIn(kind);
  const { results } = await db
    .prepare(
      `INSERT INTO said (account_id, kind, line) SELECT id, ?2, COALESCE(?3, 0) FROM accounts WHERE id IN (SELECT value FROM json_each(?1))
       ON CONFLICT DO UPDATE SET line = CASE WHEN ?3 IS NULL OR line = ?3 THEN (line + 1) % ?4 ELSE ?3 END RETURNING account_id, line`,
    )
    .bind(JSON.stringify(to), kind, line === undefined ? null : line % count, count)
    .all<{ account_id: string; line: number }>();
  return new Map(results.map((row) => [row.account_id, row.line]));
}

interface Missed { from_id: string; kind: string; payload: string; created_at: string }

/** A phone can get pushes now: sends it the newest three things it missed, oldest first, and forgets the rest. What doesn't go is kept. */
export async function sendMissed(env: Env, accountId: string, device: Device): Promise<void> {
  if (!pushConfigured(env, device)) return;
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

const missedSince = () => new Date(Date.now() - MISSED_FOR_MS).toISOString();

/** Gives up on what's too old to be news, one person's or everybody's, and counts it. */
export async function forgetOld(db: D1Database, accountId: string | null = null): Promise<void> {
  const { meta } = await db.prepare("DELETE FROM missed WHERE created_at <= ?1 AND (?2 IS NULL OR account_id = ?2)").bind(missedSince(), accountId).run();
  if (meta.changes > 0) await addOne(db, "missed_too_old", "api", meta.changes).catch((err) => console.error("could not count what got too old", err));
}

/** Finishes work after the response, such as a push. When it fails, the request still succeeds. */
export function later(c: Ctx, work: () => Promise<unknown>): void {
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
  };
}
