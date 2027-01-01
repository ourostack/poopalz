import { authenticate, type Ctx } from "./context";
import type { Env } from "./env";
import { ApiError, json, nowIso, onlyKeys, readJson } from "./http";
import { buildIdeasPush, sendPush, type Device } from "./push";
import { LIMITS, enforce } from "./ratelimit";

export interface IdeasIds { ideasCode: string | null; ideasNews: string | null; ideasPings: boolean }

/**
 * The idea board is a service of its own (ourostack/ouro-work-substrate, docs/idea-board.md), and knows people only by a
 * random code. We make each account's, so all your phones have the same one and your ideas can go when your account does.
 * `ideasNews` is where the board tells us there's news for them, and `ideasPings` whether they want to hear it on their phones.
 */
export async function ideasIds(db: D1Database, accountId: string): Promise<IdeasIds> {
  const row = await db.prepare(`UPDATE accounts SET ideas_code = COALESCE(ideas_code, lower(hex(randomblob(32)))), ideas_news = COALESCE(ideas_news, lower(hex(randomblob(32))))
    WHERE id = ?1 RETURNING ideas_code AS ideasCode, ideas_news AS ideasNews, ideas_pings AS ideasPings`).bind(accountId).first<Omit<IdeasIds, "ideasPings"> & { ideasPings: number }>();
  return row ? { ...row, ideasPings: row.ideasPings === 1 } : { ideasCode: null, ideasNews: null, ideasPings: true };
}

/**
 * Where the app tells the board to send this account's news, or null for nowhere: they turned it off, or none of their
 * phones can be told. The board keeps one address for the account, so one phone must never answer for the others.
 */
export async function ideasAddress(c: Ctx): Promise<Response> {
  const { id } = await authenticate(c);
  const { ideasNews, ideasPings } = await ideasIds(c.env.DB, id);
  const phone = await c.env.DB.prepare("SELECT 1 AS ok FROM devices WHERE account_id = ?1 LIMIT 1").bind(id).first();
  return json({ to: ideasPings && phone ? ideasNews : null });
}

/** The board gives up on us after 10 seconds, and asks again later. */
const NEWS_MS = 6000;

/**
 * The board says somebody has news, and never which idea. We say it on their phones. The board tries again later only when
 * Apple or Google couldn't take it: with their pings off, or no phone, the line on Me is how they hear.
 */
export async function ideasNews(c: Ctx): Promise<Response> {
  const until = Date.now() + NEWS_MS;
  const body = await readJson(c.request);
  onlyKeys(body, ["to", "kind", "update"]);
  const { to, kind, update } = body;
  if (typeof to !== "string" || (kind !== "answer" && kind !== "in")) throw new ApiError(400, "invalid_news", "That isn't news.");
  const db = c.env.DB;
  const { results } = await db.prepare("SELECT a.id, d.apns_token, d.environment, d.keys FROM accounts a LEFT JOIN devices d ON d.account_id = a.id AND a.ideas_pings = 1 WHERE a.ideas_news = ?1").bind(to).all<{ id: string } & (Device | { apns_token: null })>();
  if (results.length === 0) throw new ApiError(410, "gone", "Nobody's here any more.");
  await enforce(db, [[LIMITS.ideasNewsPerAccount, results[0].id]]);
  const phones = results.filter((row): row is { id: string } & Device => row.apns_token !== null);
  const answers = [...(await sendPush(c.env, phones, buildIdeasPush(kind, update === true), until)).values()];
  if (!answers.includes("reached") && answers.some((one) => one === "no_answer" || one === "refused")) throw new ApiError(503, "try_later", "Their phones couldn't be reached.");
  return json({ ok: true });
}

/** Part of deleting an account, in the same batch, so its ideas are never forgotten about. */
export function ideasGo(db: D1Database, accountId: string): D1PreparedStatement {
  return db.prepare("INSERT OR IGNORE INTO ideas_to_delete (code, at) SELECT ideas_code, ?2 FROM accounts WHERE id = ?1 AND ideas_code IS NOT NULL").bind(accountId, nowIso());
}

/** A phone can still be sending an idea as the account goes, so one deleted less than this ago is asked for again. */
const SETTLES_MS = 10 * 60_000;

/** Takes down the ideas of accounts that are gone. It runs as one goes and every hour, until the board has said yes. */
export async function deleteIdeas(env: Env): Promise<void> {
  if (!env.IDEAS_BOARD) return;
  const { results } = await env.DB.prepare("SELECT code, at FROM ideas_to_delete ORDER BY at LIMIT 100").all<{ code: string; at: string }>();
  for (const { code, at } of results) {
    try {
      const answer = await fetch(`${env.IDEAS_BOARD}/ideas`, { method: "DELETE", headers: { authorization: `Bearer ${code}` }, signal: AbortSignal.timeout(10_000) });
      if (!answer.ok) throw new Error(`the idea board said ${answer.status}`);
    } catch (err) {
      console.error("ideas not deleted yet", err);
      continue;
    }
    if (Date.now() - Date.parse(at) >= SETTLES_MS) await env.DB.prepare("DELETE FROM ideas_to_delete WHERE code = ?1").bind(code).run();
  }
}
