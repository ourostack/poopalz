import type { Account } from "./context";
import type { Env } from "./env";
import { nowIso } from "./http";
import { GUEST, type Company, type Guest, type Seated } from "./room";
import { answered, met } from "./streaks";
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
    // `goIn` goes by who sat down first, so that can't change while they stay put.
    .bind(guest.id, loo, guest.drop, guest.drop && before?.loo === loo && before.drop_id === guest.drop ? before.at : nowIso())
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
 * with most people pooping comes first, then the oldest. Two who send at the same moment both look for somebody who sat
 * down before them, so exactly one of them moves. A drop's own time won't do: one that was slow to get here happened earlier.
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
  const sat = nowIso();
  if (build.v === 2) {
    if (back) await room(env, back.loo).out(account.id);
    await env.DB
      .prepare("INSERT OR REPLACE INTO here (account_id, loo, drop_id, at) VALUES (?1, ?2, ?3, ?4)")
      .bind(account.id, own, drop.id, sat)
      .run();
    const { results } = await env.DB
      .prepare(
        `SELECT h.loo, (SELECT COUNT(*) FROM here x WHERE x.loo = h.loo AND x.drop_id IS NOT NULL) AS many, MIN(d.at) AS since
         FROM here h JOIN drops d ON d.id = h.drop_id
         WHERE d.from_id <> ?1 AND h.at > ?4 AND (h.at < ?3 OR (h.at = ?3 AND d.id < ?2))
           AND EXISTS (SELECT 1 FROM drop_recipients WHERE drop_id = d.id AND to_id = ?1)
           AND EXISTS (SELECT 1 FROM drop_recipients WHERE drop_id = ?2 AND to_id = d.from_id)
         GROUP BY h.loo ORDER BY many DESC, since LIMIT 3`,
      )
      .bind(account.id, drop.id, sat, new Date(Date.now() - LONGEST_MS).toISOString())
      .all<{ loo: string }>();
    for (const { loo } of results) {
      const seated = await sit(env, loo, guest);
      if (seated) return seated;
    }
    // Their line was down so long that a pal came in and was told they'd flushed.
    for (const loo of await lateLoos(env, drop.id, account.id)) {
      const seated = await sit(env, loo, guest);
      if (seated) return seated;
    }
  }
  return sit(env, own, guest);
}

/** Comes in on a pal's drop: to the loo that pal is in, or back to the one they were visiting. `late`: even if that pal has gone. */
export async function visit(env: Env, account: Account, drop: TheirDrop, build: Build, back: string | null, late: boolean): Promise<Seated | null> {
  const dropId = drop.id;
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
  const seated = there && (await sit(env, there.loo, guest));
  // Somebody on the loo themselves stays there.
  if (seated || !late || mine?.drop_id) return seated;
  // They're still going. If it's a block that keeps this one out, it looks as if they've gone, as it does in the feed: a
  // block must never show.
  if (there && !(await room(env, there.loo).hides(dropId, account.id))) return null;
  return comeLate(env, account, drop, guest);
}

type TheirDrop = MyDrop & { from_id: string };

/** The loos with a late pal in them for a drop, whoever's it is first if they're back in one. */
async function lateLoos(env: Env, dropId: string, hostId: string): Promise<string[]> {
  const { results } = await env.DB
    .prepare(
      `SELECT h.loo, MAX(h.account_id = ?2) AS host, COUNT(*) AS many FROM here h
       WHERE (h.account_id = ?2 AND h.drop_id IS NULL) OR EXISTS (SELECT 1 FROM late l WHERE l.loo = h.loo AND l.account_id = h.account_id AND l.drop_id = ?1)
       GROUP BY h.loo ORDER BY host DESC, many DESC LIMIT 3`,
    )
    .bind(dropId, hostId)
    .all<{ loo: string }>();
  return results.map((row) => row.loo);
}

/**
 * Whoever they came to see has flushed. If that pal is on a newer poo they told this one about, it's that loo. If not,
 * it's a loo with nobody pooping in it, and what's chucked in there waits. Nobody comes late to a 🚨, as nothing says how
 * that ended, or to somebody whose app couldn't show them who came.
 */
async function comeLate(env: Env, account: Account, drop: TheirDrop, guest: Guest): Promise<Seated | null> {
  const db = env.DB;
  if (Date.now() - Date.parse(drop.at) > LATE_WITHIN_MS) return null;
  const newer = await db
    .prepare("SELECT h.loo, h.drop_id AS id FROM here h JOIN drop_recipients r ON r.drop_id = h.drop_id AND r.to_id = ?2 WHERE h.account_id = ?1 AND h.drop_id <> ?3")
    .bind(drop.from_id, account.id, drop.id)
    .first<{ loo: string; id: string }>();
  const seated = newer && (await sit(env, newer.loo, { ...guest, visiting: newer.id }));
  if (seated) return seated;
  // With the pal who dropped it not there to be asked, this is where a block or a parting keeps somebody out.
  const host = await db
    .prepare(
      `SELECT a.name FROM drops d JOIN accounts a ON a.id = d.from_id AND a.comes_back = 1
         JOIN drop_recipients r ON r.drop_id = d.id AND r.to_id = ?2 JOIN pals p ON p.account_id = d.from_id AND p.pal_id = ?2
       WHERE d.id = ?1 AND d.type <> 'warning'
         AND NOT EXISTS (SELECT 1 FROM blocks WHERE (account_id = d.from_id AND blocked_id = ?2) OR (account_id = ?2 AND blocked_id = d.from_id))`,
    )
    .bind(drop.id, account.id)
    .first<{ name: string }>();
  if (!host) return null;
  const late: Guest = { ...guest, visiting: undefined, late: { drop: drop.id, host: drop.from_id, name: host.name } };
  const place = await meetUp(env, drop.id, await lateLoos(env, drop.id, drop.from_id), late);
  // Already in there with them, as somebody's visitor or late for somebody else's.
  if (place?.late !== drop.id) return place;
  const loo = (await whereIs(env, account.id))?.loo;
  // Only if they haven't parted since: that deletes what's kept. When they came is said once their phone gets there.
  const { meta } = await db
    .prepare(
      `INSERT INTO late (drop_id, account_id, loo, came_at, left_at) SELECT drop_id, to_id, ?3, '', '' FROM drop_recipients WHERE drop_id = ?1 AND to_id = ?2
       ON CONFLICT (drop_id, account_id) DO UPDATE SET loo = excluded.loo`,
    )
    .bind(drop.id, account.id, loo ?? "")
    .run();
  if (!meta.changes) {
    if (loo) await room(env, loo).out(account.id);
    return null;
  }
  await answered(db, drop.id, account.id);
  return place;
}

/**
 * Into one of these, or else the one set aside for this poo, so people who come at the same moment meet. Once that one has
 * closed, or keeps this one out, the next is set aside. Failing all of them, one of their own.
 */
async function meetUp(env: Env, dropId: string, loos: string[], guest: Guest): Promise<Seated | null> {
  for (const loo of loos) {
    const seated = await sit(env, loo, guest);
    if (seated) return seated;
  }
  const setAside = () => env.DB.prepare("SELECT late_loo FROM drops WHERE id = ?1").bind(dropId).first<string | null>("late_loo");
  const tried: Array<string | null> = [null, ...loos];
  for (let go = 0; go < 3; go++) {
    let loo = await setAside();
    if (tried.includes(loo)) {
      await env.DB.prepare("UPDATE drops SET late_loo = ?3 WHERE id = ?1 AND late_loo IS ?2").bind(dropId, loo, crypto.randomUUID()).run();
      loo = await setAside();
    }
    if (loo === null) break;
    const seated = await sit(env, loo, guest);
    if (seated) return seated;
    tried.push(loo);
  }
  return sit(env, crypto.randomUUID(), guest);
}

/**
 * Back in to see who came after they flushed. It's no poo: they're only somebody who is there. If they're on another one
 * by now, they stay in that loo, and what waits is shown there.
 */
export async function comeBack(env: Env, account: Account, drop: MyDrop, build: Build, back: string | null): Promise<Seated | null> {
  if (Date.now() - Date.parse(drop.at) > WAITS_FOR_MS) return null;
  const mine = await whereIs(env, account.id);
  if (mine?.drop_id) {
    const own = await env.DB.prepare("SELECT id, type, COALESCE(first_at, at) AS at FROM drops WHERE id = ?1").bind(mine.drop_id).first<MyDrop>();
    return own && goIn(env, account, own, build);
  }
  const guest: Guest = { id: account.id, name: account.name, drop: null, kind: null, back: true, ...build };
  const still = mine && mine.loo === back && (await sit(env, back, guest));
  if (still) return still;
  // Whoever is there now, on this poo first.
  const { results } = await env.DB
    .prepare(
      `SELECT h.loo FROM here h JOIN late l ON l.loo = h.loo AND l.account_id = h.account_id JOIN drops d ON d.id = l.drop_id
       WHERE d.from_id = ?1 GROUP BY h.loo ORDER BY MAX(d.id = ?2) DESC, COUNT(*) DESC LIMIT 3`,
    )
    .bind(account.id, drop.id)
    .all<{ loo: string }>();
  return meetUp(env, drop.id, results.map((row) => row.loo), guest);
}

/** A drop, or everything somebody dropped, is about to be deleted, so nobody stays in a loo they came late to for it. */
export async function deleting(env: Env, which: { drop: string } | { from: string }): Promise<void> {
  const { results } = await env.DB
    .prepare(`SELECT DISTINCT h.loo, l.drop_id AS id FROM late l JOIN here h ON h.loo = l.loo AND h.account_id = l.account_id JOIN drops d ON d.id = l.drop_id WHERE ${"drop" in which ? "d.id" : "d.from_id"} = ?1`)
    .bind("drop" in which ? which.drop : which.from)
    .all<{ loo: string; id: string }>();
  await Promise.all(results.map(({ loo, id }) => room(env, loo).deleted(id)));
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
/** How long after a poo a pal can still come in on it. */
const LATE_WITHIN_MS = 86_400_000;
/** How long what they left waits to be seen. */
export const WAITS_FOR_MS = 7 * 86_400_000;
