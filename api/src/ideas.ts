import type { Env } from "./env";
import { nowIso } from "./http";

/**
 * The idea board is a service of its own (ourostack/ouro-work-substrate, docs/idea-board.md), and knows people only by a
 * random code. We make each account's, so all your phones have the same one and your ideas can go when your account does.
 */
export async function ideasCode(db: D1Database, accountId: string): Promise<string | null> {
  return db.prepare("UPDATE accounts SET ideas_code = COALESCE(ideas_code, lower(hex(randomblob(32)))) WHERE id = ?1 RETURNING ideas_code").bind(accountId).first<string>("ideas_code");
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
