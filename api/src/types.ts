export const POO_TYPES = [
  "warning", "gassy", "baby", "perfect", "watery", "coffee", "pizza",
  "beer", "stanky", "giant", "spicy", "explosive", "goodOl",
] as const;
export type PooType = (typeof POO_TYPES)[number];

/** The eight on the reaction wheel. Any other emoji comes from the keyboard. */
export const REACTION_EMOJI = ["🙌", "👏", "😂", "🤢", "🫡", "🔥", "💪", "🧻"] as const;

/** One flag, keycap or picture, with its skin tone, or up to four joined into one. Emoji newer than this server pass too. */
const PICTURE = "\\p{Extended_Pictographic}\\uFE0F?\\p{Emoji_Modifier}?(?:[\\u{E0020}-\\u{E007E}]{1,6}\\u{E007F})?";
const ONE_EMOJI = new RegExp(`^(?:\\p{Regional_Indicator}{2}|[0-9#*]\\uFE0F?\\u20E3|${PICTURE}(?:\\u200D${PICTURE}){0,3})$`, "u");

export function isPooType(value: unknown): value is PooType {
  return typeof value === "string" && (POO_TYPES as readonly string[]).includes(value);
}

/** Exactly one emoji, and nothing anybody could write with. One of the eight loses a trailing variation selector. */
export function normalizeEmoji(value: unknown): string | undefined {
  if (typeof value !== "string" || !ONE_EMOJI.test(value)) return undefined;
  const bare = value.replace(/\uFE0F/g, "");
  return (REACTION_EMOJI as readonly string[]).find((one) => one === bare) ?? value;
}
