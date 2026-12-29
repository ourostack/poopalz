export { ApiError, base64url, errorResponse, hmacHex, json, nowIso, onlyKeys, readJson, sha256Hex } from "app-services";

/** For codes people may type: no look-alikes such as l, o, 0 and 1. */
export const INVITE_ALPHABET = "abcdefghjkmnpqrstuvwxyz23456789";

export function randomFrom(alphabet: string, length: number): string {
  const bytes = crypto.getRandomValues(new Uint8Array(length));
  let out = "";
  for (const b of bytes) out += alphabet[b % alphabet.length];
  return out;
}
