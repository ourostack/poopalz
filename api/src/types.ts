export const POO_TYPES = [
  "warning", "gassy", "baby", "perfect", "watery", "coffee", "pizza",
  "beer", "stanky", "giant", "spicy", "explosive", "goodOl",
] as const;
export type PooType = (typeof POO_TYPES)[number];

/** The reaction wheel. Unicode text only, rendered by the system font. */
export const REACTION_EMOJI = ["🙌", "👏", "😂", "🤢", "🫡", "🔥", "💪", "🧻"] as const;

export function isPooType(value: unknown): value is PooType {
  return typeof value === "string" && (POO_TYPES as readonly string[]).includes(value);
}

/** Accepts the emoji with or without a trailing variation selector. */
export function normalizeEmoji(value: unknown): string | undefined {
  if (typeof value !== "string") return undefined;
  const bare = value.replace(/\uFE0F/g, "");
  return (REACTION_EMOJI as readonly string[]).find((e) => e.replace(/\uFE0F/g, "") === bare);
}
