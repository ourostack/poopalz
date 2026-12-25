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

/** The same, for a sentence: word by word, as "torpedo" and "spicy" are fine, and with letters spaced out put back together. */
const HATEFUL_WORD = /(?<!s)nigg(?:er|a)|fagg?ot|^kikes?$|tranny|wetback|^chinks?$|^spics?$|hitler|^nazis?$|^rapists?$|^pedo(?:phile)?s?$|^retard(?:s|ed)?$/;

export const LONGEST_WORDS = 100;

/** What somebody wrote about their poo, on one line. Null when it isn't fit to send. */
export function cleanWords(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const words = value.replace(/[\p{Cc}\p{Zl}\p{Zp}\u202A-\u202E\u2066-\u2069]/gu, " ").replace(/\s+/g, " ").trim();
  const joined = words.replace(/(?<=(?:^|[\s.*_-])\S)[\s.*_-]+(?=\S(?:[\s.*_-]|$))/g, "");
  const bad = [...words.split(" "), ...joined.split(" ")].some((word) => HATEFUL_WORD.test(plain(word)));
  return words === "" || [...words].length > LONGEST_WORDS || bad ? null : words;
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
