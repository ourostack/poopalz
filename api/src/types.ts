export const POO_TYPES = [
  "warning", "gassy", "baby", "brick", "perfect", "watery", "coffee", "pizza",
  "beer", "stanky", "giant", "splash", "spicy", "explosive", "goodOl",
] as const;
export type PooType = (typeof POO_TYPES)[number];

/** Builds send `any` in this header once they can read a kind they've never heard of. The ones before that lose their whole feed over it. */
export const KINDS = "x-poopalz-kinds";
const NEW_KINDS: readonly string[] = ["brick", "splash"];

/** A kind as a phone can read it: a new one is a 💩 to a build that doesn't send `KINDS`. */
export const readable = <T extends string>(kind: T, anyKind: boolean): T | "goodOl" => (anyKind || !NEW_KINDS.includes(kind) ? kind : "goodOl");

/** The eight on the reaction wheel. Any other emoji comes from the keyboard. */
export const REACTION_EMOJI = ["🙌", "👏", "😂", "🤢", "🫡", "🔥", "💪", "🧻"] as const;

/** One that every phone draws as one, or a single picture newer than this server. */
const ONE_EMOJI = new RegExp("^(?:\\p{RGI_Emoji}|(?![\\u{0}-\\u{2FFF}])\\p{Extended_Pictographic}\\p{Emoji_Modifier}?\\uFE0F?)$", "v");

export function isPooType(value: unknown): value is PooType {
  return typeof value === "string" && (POO_TYPES as readonly string[]).includes(value);
}

/** As `PooType.emoji` in PoopalzCore. */
export const DROP_EMOJI: Record<PooType, string> = {
  warning: "🚨", gassy: "💨", baby: "👶", brick: "🧱", perfect: "👌", watery: "💦", coffee: "☕️", pizza: "🍕", beer: "🍺", stanky: "😷", giant: "🐘", splash: "🌊", spicy: "🔥",
  explosive: "💥", goodOl: "💩",
};

/** Exactly one emoji, and nothing anybody could write with. One of the eight loses a trailing variation selector. */
export function normalizeEmoji(value: unknown): string | undefined {
  if (typeof value !== "string" || !ONE_EMOJI.test(value)) return undefined;
  const bare = value.replace(/\uFE0F/g, "");
  return (REACTION_EMOJI as readonly string[]).find((one) => one === bare) ?? value;
}
