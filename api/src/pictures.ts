/** The small pictures pals make for each other: genmoji, stickers and drawings. */
import { authenticate, type Ctx } from "./context";
import { ApiError, json, nowIso } from "./http";
import { drew } from "./loo";
import { LIMITS, clientIp, enforce } from "./ratelimit";
import { addOne } from "./telemetry";

/** A phone draws them 192 across. */
const WIDEST = 256;
export const PICTURE_MAX = 200 * 1024;

/** What older builds and the lock screen show in its place. */
export const PICTURE_EMOJI = "👀";

/**
 * Whether ?1 may see picture `p`: it's theirs, or it's from a pal, about a poo they dropped or were told about. So nobody
 * sees one from somebody they don't know, even in the same loo.
 */
const SEES = `(p.from_id = ?1 OR (EXISTS (SELECT 1 FROM pals WHERE account_id = ?1 AND pal_id = p.from_id)
  AND EXISTS (SELECT 1 FROM drops d WHERE d.id = p.drop_id AND (d.from_id = ?1 OR EXISTS (SELECT 1 FROM drop_recipients WHERE drop_id = d.id AND to_id = ?1)))))`;

/** The start of a PNG, and how big it says it is. */
function isSmallPng(png: Uint8Array): boolean {
  const head = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52];
  if (png.length < 45 || !head.every((byte, i) => png[i] === byte)) return false;
  const view = new DataView(png.buffer, png.byteOffset);
  return [16, 20].every((at) => view.getUint32(at) >= 1 && view.getUint32(at) <= WIDEST);
}

/**
 * Keeps a picture about a drop of yours, or one you were told about. Reactions and things thrown then name it. With
 * `?drawn`, on a drop of yours, it's what that poo looks like from now on.
 */
export async function postPicture(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const db = c.env.DB;
  const drop = decodeURIComponent(c.params[0]);
  await enforce(db, [
    [LIMITS.picturesPerAccount, account.id],
    [LIMITS.picturesPerIp, clientIp(c.request)],
  ]);
  const tooBig = () => new ApiError(413, "picture_too_big", "That picture is too big.");
  if (Number(c.request.headers.get("content-length") ?? 0) > PICTURE_MAX) throw tooBig();
  const png = new Uint8Array(await c.request.arrayBuffer());
  if (png.length > PICTURE_MAX) throw tooBig();
  if (!isSmallPng(png)) throw new ApiError(400, "invalid_picture", `A picture is a PNG, at most ${WIDEST} across.`);
  if (await db.prepare("SELECT 1 FROM accounts WHERE id = ?1 AND muzzled = 1").bind(account.id).first()) {
    throw new ApiError(403, "muzzled", "We had to take something of yours down after a report. Write to support@poopalz.com.");
  }
  const id = crypto.randomUUID();
  const { meta } = await db.prepare(
    `INSERT INTO pictures (id, drop_id, from_id, png, at) SELECT ?1, d.id, ?3, ?4, ?5 FROM drops d
     WHERE d.id = ?2 AND (d.from_id = ?3 OR EXISTS (SELECT 1 FROM drop_recipients WHERE drop_id = d.id AND to_id = ?3))`,
  ).bind(id, drop, account.id, png, nowIso()).run();
  if (!meta.changes) throw new ApiError(404, "drop_not_found", "No such drop.");
  if (c.url.searchParams.has("drawn")) {
    const [, { meta: mine }] = await db.batch([
      db.prepare("DELETE FROM pictures WHERE id = (SELECT picture FROM drops WHERE id = ?1 AND from_id = ?2)").bind(drop, account.id),
      db.prepare("UPDATE drops SET picture = ?3 WHERE id = ?1 AND from_id = ?2").bind(drop, account.id, id),
    ]);
    if (mine.changes) {
      await drew(c.env, account.id, drop, id);
      c.ctx.waitUntil(addOne(db, "drew_poo"));
    }
  }
  return json({ id }, 201);
}

export async function getPicture(c: Ctx): Promise<Response> {
  const account = await authenticate(c);
  const found = await c.env.DB.prepare(`SELECT p.png FROM pictures p WHERE p.id = ?2 AND ${SEES}`)
    .bind(account.id, decodeURIComponent(c.params[0])).first<{ png: ArrayLike<number> }>();
  if (!found) throw new ApiError(404, "picture_not_found", "That picture is gone.");
  // No shared cache may keep it, and it's never anything but a picture.
  return new Response(new Uint8Array(found.png), {
    headers: { "content-type": "image/png", "cache-control": "private, no-store", "x-content-type-options": "nosniff" },
  });
}

/** Whether `id` is a picture this person sent about this drop. */
export const isTheirPicture = async (db: D1Database, id: unknown, dropId: string, accountId: string): Promise<boolean> =>
  typeof id === "string" && (await db.prepare("SELECT 1 FROM pictures WHERE id = ?1 AND drop_id = ?2 AND from_id = ?3").bind(id, dropId, accountId).first()) !== null;

/** The last few `from` sent that `viewer` could see, for a report. The one reported, if any, comes first. */
export async function picturesFrom(db: D1Database, viewer: string, from: string, reported: unknown): Promise<Uint8Array[]> {
  const { results } = await db.prepare(`SELECT p.png FROM pictures p WHERE p.from_id = ?2 AND ${SEES} ORDER BY p.id = ?3 DESC, p.at DESC LIMIT 5`)
    .bind(viewer, from, typeof reported === "string" ? reported : "").all<{ png: ArrayLike<number> }>();
  return results.map((one) => new Uint8Array(one.png));
}
