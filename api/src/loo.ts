import type { Account } from "./context";
import type { Env } from "./env";
import { nowIso } from "./http";
import { GUEST, type Company, type Guest, type Seated } from "./room";
import { met } from "./streaks";
import type { PooType } from "./types";

// The way into a loo. The database only suggests one: the room has the last word (room.ts).

export interface MyDrop { id: string; type: PooType; at: string }
type Build = Pick<Guest, "v" | "strangers" | "anyKind">;

const room = (env: Env, loo: string) => env.ROOMS.getByName(loo);

/** Which loo somebody is in. */
const whereIs = (env: Env, accountId: string) =>
  env.DB.prepare("SELECT loo, drop_id, at FROM here WHERE account_id = ?1").bind(accountId).first<{ loo: string; drop_id: string | null; at: string }>();

/**
 * One loo at a time: they leave the one they were in, but only once this one has let them in. Said in the database before
 * the room is asked, so a block made meanwhile finds them (`part`).
 */
async function sit(env: Env, loo: string, guest: Guest): Promise<Seated | null> {
  const before = await whereIs(env, guest.id);
  if (before?.loo === loo && before.drop_id !== guest.drop) await room(env, loo).out(guest.id);
  await env.DB
    .prepare("INSERT OR REPLACE INTO here (account_id, loo, drop_id, at) VALUES (?1, ?2, ?3, ?4)")
    .bind(guest.id, loo, guest.drop, nowIso())
    .run();
  const drew = guest.drop && (await env.DB.prepare("SELECT picture FROM drops WHERE id = ?1").bind(guest.drop).first<string>("picture"));
  const seated = await room(env, loo).sit({ ...guest, picture: drew || undefined }, loo);
  const elsewhere = before && before.loo !== loo ? before : null;
  if (seated) {
    await met(env, loo, guest.id);
    if (elsewhere) await room(env, elsewhere.loo).out(guest.id);
  } else if (elsewhere) {
    await env.DB
      .prepare("UPDATE here SET loo = ?3, drop_id = ?4, at = ?5 WHERE account_id = ?1 AND loo = ?2")
      .bind(guest.id, loo, elsewhere.loo, elsewhere.drop_id, elsewhere.at)
      .run();
  } else {
    await env.DB.prepare("DELETE FROM here WHERE account_id = ?1 AND loo = ?2").bind(guest.id, loo).run();
  }
  return seated;
}

/**
 * Finds somebody who is pooping a loo: a pal's, if they told each other and the pal is still in it, or their own. The one
 * with most people pooping comes first, then the oldest. Two who send at the same moment both look for an earlier drop,
 * so exactly one of them moves.
 */
export async function goIn(env: Env, account: Account, drop: MyDrop, build: Build): Promise<Seated | null> {
  if (Date.now() - Date.parse(drop.at) > LONGEST_MS) return null;
  const guest: Guest = { id: account.id, name: account.name, drop: drop.id, kind: drop.type, ...build };
  const back = await whereIs(env, account.id);
  if (back?.drop_id === drop.id) {
    const seated = await sit(env, back.loo, guest);
    if (seated) return seated;
  }
  const own = crypto.randomUUID();
  if (build.v === 2) {
    if (back) await room(env, back.loo).out(account.id);
    await env.DB
      .prepare("INSERT OR REPLACE INTO here (account_id, loo, drop_id, at) VALUES (?1, ?2, ?3, ?4)")
      .bind(account.id, own, drop.id, nowIso())
      .run();
    const { results } = await env.DB
      .prepare(
        `SELECT h.loo, (SELECT COUNT(*) FROM here x WHERE x.loo = h.loo AND x.drop_id IS NOT NULL) AS many, MIN(d.at) AS since
         FROM here h JOIN drops d ON d.id = h.drop_id
         WHERE d.from_id <> ?1 AND h.at > ?4 AND (d.at < ?3 OR (d.at = ?3 AND d.id < ?2))
           AND EXISTS (SELECT 1 FROM drop_recipients WHERE drop_id = d.id AND to_id = ?1)
           AND EXISTS (SELECT 1 FROM drop_recipients WHERE drop_id = ?2 AND to_id = d.from_id)
         GROUP BY h.loo ORDER BY many DESC, since LIMIT 3`,
      )
      .bind(account.id, drop.id, drop.at, new Date(Date.now() - LONGEST_MS).toISOString())
      .all<{ loo: string }>();
    for (const { loo } of results) {
      const seated = await sit(env, loo, guest);
      if (seated) return seated;
    }
  }
  return sit(env, own, guest);
}

/** Comes in on a pal's drop: to the loo that pal is in, or back to the one they were visiting. */
export async function visit(env: Env, account: Account, dropId: string, build: Build, back: string | null): Promise<Seated | null> {
  const guest: Guest = { id: account.id, name: account.name, drop: null, kind: null, visiting: dropId, ...build };
  const [there, mine] = await Promise.all([
    env.DB.prepare("SELECT loo FROM here WHERE drop_id = ?1").bind(dropId).first<{ loo: string }>(),
    whereIs(env, account.id),
  ]);
  // Already in there. Their pal may have flushed while the line was down, but the others haven't. Somebody pooping who
  // taps the push of a pal in the same loo is still pooping.
  if (mine && (mine.loo === back || (mine.drop_id !== null && mine.loo === there?.loo))) {
    const own = mine.drop_id && (await env.DB.prepare("SELECT type FROM drops WHERE id = ?1").bind(mine.drop_id).first<{ type: PooType }>());
    return sit(env, mine.loo, own ? { ...guest, visiting: undefined, drop: mine.drop_id, kind: own.type } : guest);
  }
  return there && sit(env, there.loo, guest);
}

/** Opens the line of somebody who has a place. */
export async function open(env: Env, accountId: string): Promise<Response | null> {
  const place = await whereIs(env, accountId);
  if (!place) return null;
  const res = await room(env, place.loo).fetch("https://room/", { headers: { upgrade: "websocket", [GUEST]: accountId } });
  return res.status === 101 ? res : null;
}

/** Who should hear that somebody has just come in, because their phone is away. */
export async function company(env: Env, accountId: string): Promise<Company[]> {
  const place = await whereIs(env, accountId);
  return place && place.drop_id === null ? room(env, place.loo).company(accountId) : [];
}

/** "Me too", from the loo they're visiting, or their 🚨 has landed. Null when they aren't in one, or are only visiting by the time a `late` one gets here. */
export async function goToo(env: Env, account: Account, drop: MyDrop, told: string[], late: boolean): Promise<Seated | null> {
  const place = await whereIs(env, account.id);
  if (!place || (place.drop_id === null ? late : place.drop_id !== drop.id)) return null;
  const seated = await room(env, place.loo).too(account.id, drop.id, drop.type, told);
  if (seated) {
    await env.DB.prepare("UPDATE here SET drop_id = ?1 WHERE account_id = ?2 AND loo = ?3").bind(drop.id, account.id, place.loo).run();
    await met(env, place.loo, account.id);
  }
  return seated;
}

/** A reaction to somebody's poo falls into the loo they're in. True when they saw it there. A loo that fails only costs that. */
export async function reacted(env: Env, dropId: string, name: string, emoji: string, picture: string | null, at: string, thrown: boolean): Promise<boolean> {
  try {
    const place = await env.DB.prepare("SELECT loo FROM here WHERE drop_id = ?1").bind(dropId).first<{ loo: string }>();
    return place !== null && (await room(env, place.loo).reacted(dropId, name, emoji, picture, at, thrown));
  } catch (error) {
    console.error("reaction missed the loo", error);
    return false;
  }
}

/** Somebody has drawn the poo they're having, and their face shows it to the pals who were told. A loo that fails only costs that. */
export async function drew(env: Env, accountId: string, dropId: string, picture: string): Promise<void> {
  try {
    const place = await whereIs(env, accountId);
    if (place?.drop_id === dropId) await room(env, place.loo).drew(accountId, picture);
  } catch (error) {
    console.error("drawing missed the loo", error);
  }
}

/** Two people who aren't pals any more don't stay in one loo. The second one goes. */
export async function part(env: Env, a: string, b: string): Promise<void> {
  const { results } = await env.DB.prepare("SELECT DISTINCT loo FROM here WHERE account_id IN (?1, ?2)").bind(a, b).all<{ loo: string }>();
  await Promise.all(results.map(({ loo }) => room(env, loo).part(a, b)));
}

/** Who has this seat in the loo somebody is in, and whether they can see who it is. Null if they've moved to another loo since. */
export async function sittingAt(env: Env, accountId: string, loo: unknown, seat: number): Promise<{ id: string; named: boolean } | null> {
  const place = await whereIs(env, accountId);
  return place?.loo === loo ? room(env, place!.loo).at(accountId, seat) : null;
}

/** Gone, wherever they are: they flushed, whether or not their line got to say so (only if they're still in on `dropId`), or are deleting their account. */
export async function leave(env: Env, accountId: string, dropId?: string): Promise<void> {
  const place = await whereIs(env, accountId);
  if (place && (dropId === undefined || place.drop_id === dropId)) await room(env, place.loo).out(accountId, dropId !== undefined);
}

/** Nobody sits this long. Past it, a place is one whose room never heard about it. */
export const LONGEST_MS = 6 * 3_600_000;
