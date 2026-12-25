import { ApiError } from "./http";

/** Same rule as `Handle` in PoopalzCore. Generated handles (`ari-7k2`) fit it too. */
const HANDLE = /^[a-z0-9](?:[a-z0-9_-]{1,18})[a-z0-9]$/;
const RESERVED = new Set([
  "admin", "administrator", "api", "apple", "help", "mod", "moderator", "official", "poopalz", "root", "security",
  "staff", "support", "system", "team",
]);
// Slurs and abuse, matched after undoing the usual digit swaps. Potty humour is the point of the app and stays.
const HATEFUL = /nigg(?:er|a)|fagg?ot|kike|tranny|wetback|chink|spic$|^spic|hitler|nazi|rapist|pedo(?:phile)?$|retard/;

const plain = (text: string): string =>
  text
    .normalize("NFKD")
    .toLowerCase()
    .replace(/[0134578@$]/g, (c) => ({ "0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t", "8": "b", "@": "a", $: "s" })[c]!)
    .replace(/[^a-z]/g, "");

const hateful = (text: string): boolean => HATEFUL.test(plain(text));

// The same, for a sentence. Word by word, as "torpedo" and "spicy" are fine.
const HATEFUL_WORD = /^(?:nigg(?:er|a|ah)s?|\w*fagg?ots?|kikes?|trann(?:y|ies)|wetbacks?|chinks?|spics?|gooks?|pakis?|coons?|\w*hitler|(?:neo)?nazis?|rapists?|pa?edo(?:phile)?s?|retard(?:s|ed)?|kys)$/;
/** With the letters spaced out. Only words that two short ones never make by accident, as "go ok" does. */
const HATEFUL_PIECES = /^(?:nigg(?:er|a)s?|fagg?ots?|kikes?|tranny|wetback|hitler|retard)$/;
const FINE = /\bspic and span\b|\bchinks? in (?:the|my|his|her|your|their) \w+|\bmaine coons?\b/g;
const THREAT = /\bkill (?:yo)?ur ?self\b/;
/** Letters from other alphabets that look like ours. */
const LOOKALIKES: Record<string, string> = { "а": "a", "е": "e", "ё": "e", "і": "i", "ї": "i", "о": "o", "р": "p", "с": "c", "к": "k", "т": "t", "г": "r", "ѕ": "s", "һ": "h", "ɡ": "g", "α": "a", "ε": "e", "ι": "i", "κ": "k", "ο": "o" };
/** Nothing to see, though Unicode calls some of them letters. A joiner is part of an emoji. */
const INVISIBLE = /[\u115F\u1160\u2800\u3164\uFFA0]|(?![\u200D\u{E0020}-\u{E007F}])\p{Cf}/gu;

export const LONGEST_WORDS = 100;

function isHateful(words: string): boolean {
  const letters = words.normalize("NFKD").toLowerCase().replace(/[\p{M}\p{Cf}]/gu, "").replace(/[^a-z0-9\s]/gu, (c) => LOOKALIKES[c] ?? c).replace(/(?<=[a-z])[!|](?=[a-z])/g, "i");
  // "k1ke" and "kike1".
  return [letters.replace(/[0134578@$]/g, (c) => ({ "0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t", "8": "b", "@": "a", $: "s" })[c]!), letters.replace(/\d/g, " ")].some((text) => {
    const all = text.split(/[^a-z]+/).filter(Boolean).join(" ").replace(FINE, " ");
    const each = all.split(" ");
    if (THREAT.test(all) || each.some((word) => HATEFUL_WORD.test(word))) return true;
    return each.some((_, start) => {
      let joined = "";
      for (let end = start; end < each.length && each[end].length <= 3 && joined.length < 10; end++) {
        joined += each[end];
        if (HATEFUL_PIECES.test(joined)) return true;
      }
      return false;
    });
  });
}

/** What somebody wrote about their poo, on one line. Null when it isn't fit to send. */
export function cleanWords(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const words = value.replace(/[\p{Cc}\p{Zl}\p{Zp}]/gu, " ").replace(INVISIBLE, "").replace(/\s+/g, " ").trim();
  return !/[^\s\u200D\uFE0F]/u.test(words) || [...words].length > LONGEST_WORDS || isHateful(words) ? null : words;
}

export function assertKind(text: string, code: "invalid_name" | "invalid_handle"): void {
  if (hateful(text)) throw new ApiError(400, code, "Let's keep it friendly. Try another one.");
}

/** A handle as stored: lowercase, no leading @. Throws `invalid_handle` with words a person can act on. */
export function cleanHandle(value: unknown): string {
  const handle = typeof value === "string" ? value.trim().replace(/^@/, "").toLowerCase() : "";
  if (!HANDLE.test(handle)) {
    throw new ApiError(400, "invalid_handle", "Use 3 to 20 letters, numbers, - or _, starting and ending with a letter or number.");
  }
  if (RESERVED.has(handle)) throw new ApiError(400, "invalid_handle", "That one's reserved. Try another.");
  assertKind(handle, "invalid_handle");
  return handle;
}

/** The first free handle near a taken one: ari2, ari3, … */
export async function suggestHandle(db: D1Database, handle: string): Promise<string | undefined> {
  const base = handle.slice(0, 17).replace(/[-_]+$/, "");
  const options = [2, 3, 4, 5, 6, 7, 8, 9].map((n) => `${base}${n}`).concat(`${base}${100 + Math.floor(Math.random() * 900)}`);
  const { results } = await db
    .prepare(`SELECT handle FROM accounts WHERE handle IN (${options.map((_, i) => `?${i + 1}`).join(",")})`)
    .bind(...options)
    .all<{ handle: string }>();
  const taken = new Set(results.map((r) => r.handle));
  return options.find((o) => !taken.has(o));
}
