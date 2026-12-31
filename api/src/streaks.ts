import type { Env } from "./env";

// A streak belongs to two pals: "You + Riley 🔥 12". It goes up once for each date either of them went and the other
// answered: reacted, came in, or went too. If neither goes, it waits. We keep who answered which drop, and work it out.
// One added from earlier counts only if they answered: nobody was told, so nobody missed it.

const DAY_MS = 86_400_000;
/** How long an answer still counts for the date of the drop. */
const ANSWER_WITHIN_MS = 2 * DAY_MS;
const DATE = /^\d{4}-\d{2}-\d{2}$/;

/** The date the phone gave, unless its clock is off by more than any place on Earth could be. */
export function dayOf(given: unknown, at: string): string {
  const utc = at.slice(0, 10);
  const off = typeof given === "string" && DATE.test(given) ? Math.abs(Date.parse(given) - Date.parse(utc)) : NaN;
  return off <= DAY_MS ? (given as string) : utc;
}

/** They answered a drop they were told about, unless it's from long ago. */
export async function answered(db: D1Database, dropId: string, accountId: string): Promise<void> {
  await db
    .prepare(
      `INSERT OR IGNORE INTO answers (drop_id, account_id)
       SELECT d.id, r.to_id FROM drops d JOIN drop_recipients r ON r.drop_id = d.id AND r.to_id = ?2 WHERE d.id = ?1 AND COALESCE(d.first_at, d.at) > ?3`,
    )
    .bind(dropId, accountId, new Date(Date.now() - ANSWER_WITHIN_MS).toISOString())
    .run();
}

/** They've sat down in a loo: they and everybody there who told each other have answered. Everybody pooping shares one date. */
export async function met(env: Env, loo: string, accountId: string): Promise<void> {
  await env.DB.batch([
    env.DB
      .prepare(
        `INSERT OR IGNORE INTO answers (drop_id, account_id)
         SELECT theirs.drop_id, other.account_id FROM here theirs JOIN here other ON other.loo = theirs.loo
         JOIN drop_recipients r ON r.drop_id = theirs.drop_id AND r.to_id = other.account_id
         WHERE theirs.loo = ?1 AND ?2 IN (theirs.account_id, other.account_id)
           -- Somebody they left out of their own poo must not learn from this that they're here.
           AND (other.drop_id IS NULL OR EXISTS (SELECT 1 FROM drop_recipients b WHERE b.drop_id = other.drop_id AND b.to_id = theirs.account_id))`,
      )
      .bind(loo, accountId),
    env.DB
      .prepare(
        `UPDATE drops SET day = (SELECT COALESCE(d.day, substr(d.at, 1, 10)) FROM here h JOIN drops d ON d.id = h.drop_id WHERE h.loo = ?1 ORDER BY d.at LIMIT 1)
         WHERE id = (SELECT drop_id FROM here WHERE account_id = ?2 AND loo = ?1)`,
      )
      .bind(loo, accountId),
  ]);
}

/** Runs something a pal does to `accountId`, and answers what it made their streak, or 0 when it didn't go up or we can't tell. */
export async function rise<T>(db: D1Database, accountId: string, pal: string, what: () => Promise<T>): Promise<[T, number]> {
  const now = async () => {
    try {
      return (await streaks(db, accountId, pal)).get(pal)?.streak ?? 0;
    } catch (err) {
      console.error("streak failed", err);
      return null;
    }
  };
  const before = await now();
  const done = await what();
  const after = await now();
  return [done, before !== null && after !== null && after > before ? after : 0];
}

export interface Streak { streak: number; best: number }

/** Dates in order, each answered or not. Two dates running with no answer end it, once it's too late to answer them. */
export function count(days: { day: string; answered: boolean }[], now = Date.now()): Streak {
  // A date can be a day behind ours where they are.
  const settled = new Date(now - ANSWER_WITHIN_MS - DAY_MS).toISOString().slice(0, 10);
  let [streak, best, missed] = [0, 0, 0];
  for (const { day, answered } of days) {
    if (answered) {
      missed = 0;
      best = Math.max(best, ++streak);
    } else if (day < settled && ++missed === 2) {
      streak = 0;
    }
  }
  return { streak, best };
}

/** Somebody's streak with each pal, or only with `pal`. */
export async function streaks(db: D1Database, accountId: string, pal?: string): Promise<Map<string, Streak>> {
  const { results } = await db
    .prepare(
      `SELECT pal, day, MAX(answered) AS answered FROM (
         SELECT r.to_id AS pal, COALESCE(d.day, substr(d.at, 1, 10)) AS day, d.earlier,
           EXISTS (SELECT 1 FROM answers a WHERE a.drop_id = d.id AND a.account_id = r.to_id) AS answered
         FROM drops d JOIN drop_recipients r ON r.drop_id = d.id WHERE d.from_id = ?1
         UNION ALL
         SELECT d.from_id, COALESCE(d.day, substr(d.at, 1, 10)), d.earlier, EXISTS (SELECT 1 FROM answers a WHERE a.drop_id = d.id AND a.account_id = ?1)
         FROM drop_recipients r JOIN drops d ON d.id = r.drop_id WHERE r.to_id = ?1)
       WHERE pal IN (SELECT pal_id FROM pals WHERE account_id = ?1) AND (?2 IS NULL OR pal = ?2) AND (answered OR NOT earlier)
       GROUP BY pal, day ORDER BY pal, day`,
    )
    .bind(accountId, pal ?? null)
    .all<{ pal: string; day: string; answered: number }>();
  const days = new Map<string, { day: string; answered: boolean }[]>();
  for (const { pal, day, answered } of results) {
    const all = days.get(pal) ?? [];
    all.push({ day, answered: answered === 1 });
    days.set(pal, all);
  }
  return new Map([...days].map(([pal, all]) => [pal, count(all)]));
}
