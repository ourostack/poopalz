import { base64url } from "./http";

/** What a phone or a browser gives us to lock its pushes with, as a browser writes them: a P-256 key, and a secret of 16 bytes. */
export interface PushKeys { p256dh: string; auth: string }

export const fromBase64url = (text: string) => Uint8Array.from(atob(text.replace(/-/g, "+").replace(/_/g, "/")), (char) => char.charCodeAt(0));
const P256 = { name: "ECDH", namedCurve: "P-256" };
const theirs = (p256dh: string) => crypto.subtle.importKey("raw", fromBase64url(p256dh), P256, false, []);

/** The keys, when they're ones we can lock with. */
export async function readKeys(value: unknown): Promise<PushKeys | undefined> {
  const { p256dh, auth } = (value ?? {}) as Record<string, unknown>;
  if (typeof p256dh !== "string" || typeof auth !== "string" || !/^B[\w-]{86}$/.test(p256dh) || !/^[\w-]{22}$/.test(auth)) return undefined;
  return theirs(p256dh).then(() => ({ p256dh, auth }), () => undefined);
}

const join = (...parts: Uint8Array[]) => {
  const all = new Uint8Array(parts.reduce((size, part) => size + part.length, 0));
  let at = 0;
  for (const part of parts) {
    all.set(part, at);
    at += part.length;
  }
  return all;
};

/** Locks a push so that only the phone or browser with the other half of these keys can read it: RFC 8291, which every browser knows. */
export async function lock({ p256dh, auth }: PushKeys, words: string): Promise<Uint8Array> {
  const text = new TextEncoder();
  const stretch = async (salt: Uint8Array, from: ArrayBuffer | Uint8Array, info: Uint8Array, size: number) =>
    new Uint8Array(await crypto.subtle.deriveBits({ name: "HKDF", hash: "SHA-256", salt, info }, await crypto.subtle.importKey("raw", from, "HKDF", false, ["deriveBits"]), size * 8));

  const ours = (await crypto.subtle.generateKey(P256, true, ["deriveBits"])) as CryptoKeyPair;
  const ourHalf = new Uint8Array((await crypto.subtle.exportKey("raw", ours.publicKey)) as ArrayBuffer);
  // Cloudflare's types call `public` something else.
  const shared = await crypto.subtle.deriveBits({ name: "ECDH", public: await theirs(p256dh) } as unknown as SubtleCryptoDeriveKeyAlgorithm, ours.privateKey, 256);
  const secret = await stretch(fromBase64url(auth), shared, join(text.encode("WebPush: info\0"), fromBase64url(p256dh), ourHalf), 32);

  const salt = crypto.getRandomValues(new Uint8Array(16));
  const key = await crypto.subtle.importKey("raw", await stretch(salt, secret, text.encode("Content-Encoding: aes128gcm\0"), 16), "AES-GCM", false, ["encrypt"]);
  const iv = await stretch(salt, secret, text.encode("Content-Encoding: nonce\0"), 12);
  // A 2 marks the last record, and there's only one.
  const locked = await crypto.subtle.encrypt({ name: "AES-GCM", iv }, key, join(text.encode(words), Uint8Array.of(2)));
  // The salt, records of 4096 bytes, and our half of the key, which is 65 long.
  return join(salt, Uint8Array.of(0, 0, 16, 0, 65), ourHalf, new Uint8Array(locked));
}

export const lockedText = async (keys: PushKeys, words: string) => base64url(await lock(keys, words));
