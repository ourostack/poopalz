// The list for a phone the app isn't on yet: who wants to hear, and the one message they get when it's there.
// Nothing here names an app. `db` is a D1 database with api/migrations' `waitlist` table.

// Deliberately plain: one @, a dot in the domain, no spaces, sane lengths.
const EMAIL = /^[^\s@<>",;:]{1,64}@[^\s@<>",;:]{1,253}\.[^\s@<>",;:]{2,63}$/;
export const validEmail = (e) => typeof e === "string" && e.length <= 254 && EMAIL.test(e) && !e.includes("..");

/** The one spelling we keep of an email address or phone number, so the same person is one row; otherwise null. */
export function readContact(input, country) {
  // Contacts apps can wrap a number in invisible direction marks, and write "+44 (0)20" for +44 20.
  const text = String(input ?? "").replace(/\p{Cf}/gu, "").trim().toLowerCase();
  if (text.includes("@")) return validEmail(text) ? text : null;
  if (!/^[+\d\s().\-\u2010-\u2015]+$/.test(text)) return null;
  const abroad = /^(\+|00)/.test(text);
  const digits = (abroad ? text.replace("(0)", "").replace(/^00/, "") : text).replace(/\D/g, "");
  if (abroad && !digits.startsWith("1")) return /^[2-9]\d{7,14}$/.test(digits) ? `+${digits}` : null;
  // Without a country code we only know what a number means in the US and Canada.
  const american = /^1?([2-9]\d{2}[2-9]\d{6})$/.exec(digits)?.[1];
  return american && (abroad || ["US", "CA"].includes(country)) ? `+1${american}` : null;
}

/** Someone already on the list stays as they are; an invite is added if they came without one. */
export const join = (db, contact, invite) => db
  .prepare("INSERT INTO waitlist (contact, invite_code, created_at) VALUES (?1, ?2, ?3) ON CONFLICT (contact) DO UPDATE SET invite_code = ?2 WHERE invite_code IS NULL")
  .bind(contact, invite, new Date().toISOString()).run();

/** Thrown by a sender when this one person can't be reached, so there's no use trying them again. */
export class Unreachable extends Error {}

/**
 * Tells people the app is there, then forgets them. Run it every hour once it is: each run takes the next 40.
 * `send` is { email, text }, each (contact, inviteCode) => Promise. People stay listed while there's no way to reach them.
 */
export async function tellEveryone(db, send) {
  // Left from a run that was cut off, or a message that may have gone out. Telling them again could be twice.
  await db.prepare("DELETE FROM waitlist WHERE told_at < ?1").bind(new Date(Date.now() - 86_400_000).toISOString()).run();
  const { results } = await db
    .prepare("SELECT contact, invite_code FROM waitlist WHERE told_at IS NULL AND ((?1 AND contact LIKE '%@%') OR (?2 AND contact NOT LIKE '%@%')) ORDER BY random() LIMIT 40")
    .bind(send.email ? 1 : 0, send.text ? 1 : 0).all();
  for (const { contact, invite_code } of results) {
    const { meta } = await db.prepare("UPDATE waitlist SET told_at = ?2 WHERE contact = ?1 AND told_at IS NULL").bind(contact, new Date().toISOString()).run();
    if (!meta.changes) continue;
    try {
      await (contact.includes("@") ? send.email : send.text)(contact, invite_code);
    } catch (err) {
      if (!(err instanceof Unreachable)) {
        // A code means it was turned down, so they can wait for the next run. Without one it may have gone out.
        console.error("launch message failed", err?.code ?? "unknown");
        if (err?.code) await db.prepare("UPDATE waitlist SET told_at = NULL WHERE contact = ?1").bind(contact).run();
        break;
      }
    }
    await db.prepare("DELETE FROM waitlist WHERE contact = ?1").bind(contact).run();
  }
  const { waiting } = await db.prepare("SELECT count(*) AS waiting FROM waitlist WHERE contact NOT LIKE '%@%'").first();
  if (waiting && !send.text) console.error(`${waiting} people asked for a text, and nothing here can send one`);
}
