import type { Env } from "./env";
import { ApiError, nowIso, sha256Hex } from "./http";
import { addOne } from "./telemetry";
import { linesIn, pushConfigured, sendPush, type Answer, type Device, type Lines, type PushMessage } from "./push";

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
 * somebody's own words.
 */
export function notify(c: Ctx, to: string[], from: string, lines: Lines | null, build: (line: number) => PushMessage): void {
  if (!pushConfigured(c.env)) return;
  const db = c.env.DB;
  later(c, async () => {
    const { results } = await db
      .prepare(
        `SELECT t.value AS account_id, d.apns_token, d.environment FROM json_each(?1) t LEFT JOIN devices d ON d.account_id = t.value
         WHERE t.value NOT IN (SELECT account_id FROM pals WHERE pal_id = ?2 AND muted = 1)`,
      )
      .bind(JSON.stringify(to), from)
      .all<{ account_id: string; apns_token: string | null; environment: Device["environment"] }>();
    const phones = Map.groupBy(results, (row) => row.account_id);
    const line = lines ? await nextLines(db, [...phones.keys()], lines) : new Map<string, number>();
    await Promise.all([...Map.groupBy(phones.keys(), (id) => line.get(id) ?? 0)].map(async ([n, ids]) => {
      const message = build(n);
      const devices = ids.flatMap((id) => phones.get(id)!).filter((r): r is typeof r & Device => r.apns_token !== null);
      const answers = await sendPush(c.env, devices, message);
      const told = new Set(devices.filter((r) => answers.get(r.apns_token) === "reached").map((r) => r.account_id));
      if (told.size > 0) for (const what of message.counts) later(c, () => addOne(db, `pushed_${what}`, "api", told.size));
      const missed = ids.filter((id) => !told.has(id));
      // Company is only news while they're there.
      if (message.payload.kind === "company") return;
      for (const [end, who] of Map.groupBy(ids, (id) => howItWent(phones.get(id)!.map((row) => answers.get(row.apns_token ?? ""))))) {
        later(c, () => addOne(db, `told_${end}`, "api", who.length));
      }
      if (missed.length === 0) return;
      await db
        .prepare("INSERT OR REPLACE INTO missed (account_id, from_id, kind, payload, created_at) SELECT value, ?2, ?3, ?4, ?5 FROM json_each(?1) WHERE true")
        .bind(JSON.stringify(missed), from, message.payload.kind, JSON.stringify(message.payload), nowIso())
        .run();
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

/** A phone can get pushes now: sends it the newest three things it missed, oldest first, and forgets the rest. Once one won't go, it and the rest are kept for next time. */
export async function sendMissed(env: Env, accountId: string, device: Device): Promise<void> {
  if (!pushConfigured(env, device)) return;
  const [fresh] = await env.DB.batch<{ from_id: string; kind: string; payload: string; created_at: string }>([
    // Not from somebody they've muted since, or about details that have been taken back.
    env.DB.prepare(
      `SELECT from_id, kind, payload, created_at FROM missed m WHERE account_id = ?1 AND created_at > ?2
         AND NOT EXISTS (SELECT 1 FROM pals WHERE account_id = ?1 AND pal_id = m.from_id AND muted = 1)
         AND (kind <> 'details' OR EXISTS (SELECT 1 FROM drop_recipients WHERE drop_id = json_extract(m.payload, '$.dropId') AND to_id = ?1 AND details IS NOT NULL))
       ORDER BY created_at DESC LIMIT 3`,
    ).bind(accountId, missedSince()),
    env.DB.prepare("DELETE FROM missed WHERE account_id = ?1").bind(accountId),
  ]);
  const waiting = fresh.results.reverse();
  while (waiting.length > 0) {
    const answers = await sendPush(env, [device], { payload: JSON.parse(waiting[0].payload), counts: [] });
    if (answers.get(device.apns_token) !== "reached") break;
    waiting.shift();
  }
  if (waiting.length === 0) return;
  // Unless there's a newer one from them by now.
  const keep = env.DB.prepare("INSERT OR IGNORE INTO missed (account_id, from_id, kind, payload, created_at) VALUES (?1, ?2, ?3, ?4, ?5)");
  await env.DB.batch(waiting.map((row) => keep.bind(accountId, row.from_id, row.kind, row.payload, row.created_at)));
}

/** Anything missed before this is too old to push. */
export const missedSince = () => new Date(Date.now() - MISSED_FOR_MS).toISOString();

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
