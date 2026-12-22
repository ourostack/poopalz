// The list for a phone the app isn't on yet: who wants to hear, and the one message they get when it's there.
// Nothing here names an app. `db` is a D1 database with api/migrations' `waitlist` table.

// Deliberately plain: one @, a dot in the domain, no spaces, sane lengths.
const EMAIL = /^[^\s@]{1,64}@[^\s@]{1,253}\.[^\s@]{2,63}$/;
export const validEmail = (e) => typeof e === "string" && e.length <= 254 && EMAIL.test(e);

/** The one spelling we keep of an email address or phone number, so the same person is one row; otherwise null. */
export function readContact(input, country) {
  const text = String(input ?? "").trim().toLowerCase();
  if (text.includes("@")) return validEmail(text) ? text : null;
  if (!/^[+\d\s().\-\u2010-\u2015\u00a0]+$/.test(text)) return null;
  const digits = text.replace(/\D/g, "");
  if (/^(\+|00)/.test(text)) {
    const number = digits.replace(/^00/, "");
    return /^[1-9]\d{7,14}$/.test(number) ? `+${number}` : null;
  }
  // Without a country code we only know what the number means in the US and Canada.
  const local = /^1?([2-9]\d{9})$/.exec(digits)?.[1];
  return local && ["US", "CA"].includes(country) ? `+1${local}` : null;
}

/** Someone already on the list stays as they are; an invite is added if they came without one. */
export const join = (db, contact, invite) => db
  .prepare("INSERT INTO waitlist (contact, invite_code, created_at) VALUES (?1, ?2, ?3) ON CONFLICT (contact) DO UPDATE SET invite_code = ?2 WHERE invite_code IS NULL")
  .bind(contact, invite, new Date().toISOString()).run();

/**
 * Tells people the app is there, then forgets them. Run it every hour once it is: each run takes the next 40.
 * `send` is { email, text }, each (contact, inviteCode) => Promise. People stay listed while there's no way to reach them.
 */
export async function tellEveryone(db, send) {
  const { results } = await db
    .prepare("SELECT contact, invite_code FROM waitlist WHERE told_at IS NULL AND ((?1 AND contact LIKE '%@%') OR (?2 AND contact NOT LIKE '%@%')) ORDER BY random() LIMIT 40")
    .bind(send.email ? 1 : 0, send.text ? 1 : 0).all();
  for (const { contact, invite_code } of results) {
    // Marked first: a run that dies here skips one person instead of telling them twice.
    const { meta } = await db.prepare("UPDATE waitlist SET told_at = ?2 WHERE contact = ?1 AND told_at IS NULL").bind(contact, new Date().toISOString()).run();
    if (!meta.changes) continue;
    try {
      await (contact.includes("@") ? send.email : send.text)(contact, invite_code);
    } catch (err) {
      console.error("launch message failed", err?.code ?? "unknown");
      await db.prepare("UPDATE waitlist SET told_at = NULL WHERE contact = ?1").bind(contact).run();
      continue;
    }
    await db.prepare("DELETE FROM waitlist WHERE contact = ?1").bind(contact).run();
  }
  const { waiting } = await db.prepare("SELECT count(*) AS waiting FROM waitlist WHERE contact NOT LIKE '%@%'").first();
  if (waiting && !send.text) console.error(`${waiting} people asked for a text, and nothing here can send one`);
}
