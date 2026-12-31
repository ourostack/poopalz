/** The phone's or browser's side of a locked push. It shares nothing with src/lock.ts, and lock.test.ts checks it against the standard's own example. */
export const bytes = (text: string) => Uint8Array.from(atob(text.replace(/-/g, "+").replace(/_/g, "/")), (char) => char.charCodeAt(0));
export const text = (from: Uint8Array) => btoa(String.fromCharCode(...from)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const P256 = { name: "ECDH", namedCurve: "P-256" };

export interface Receiver { keys: { p256dh: string; auth: string }; privateKey: CryptoKey }

export async function receiver(): Promise<Receiver> {
  const pair = (await crypto.subtle.generateKey(P256, true, ["deriveBits"])) as CryptoKeyPair;
  const p256dh = text(new Uint8Array((await crypto.subtle.exportKey("raw", pair.publicKey)) as ArrayBuffer));
  return { keys: { p256dh, auth: text(crypto.getRandomValues(new Uint8Array(16))) }, privateKey: pair.privateKey };
}

const hmac = async (key: Uint8Array, data: number[]) =>
  new Uint8Array(await crypto.subtle.sign("HMAC", await crypto.subtle.importKey("raw", key, { name: "HMAC", hash: "SHA-256" }, false, ["sign"]), Uint8Array.from(data)));
const ascii = (words: string) => [...words].map((char) => char.charCodeAt(0));

export async function unlock({ keys, privateKey }: Receiver, locked: Uint8Array): Promise<string> {
  const salt = locked.slice(0, 16);
  const size = locked[20];
  // A browser refuses a record longer than the header says.
  const record = new DataView(locked.buffer, locked.byteOffset).getUint32(16);
  if (record < 18 || locked.length - 21 - size > record) throw new Error("the record is longer than it says");
  const sender = locked.slice(21, 21 + size);
  const from = await crypto.subtle.importKey("raw", sender, P256, false, []);
  const shared = new Uint8Array(await crypto.subtle.deriveBits({ name: "ECDH", public: from } as unknown as SubtleCryptoDeriveKeyAlgorithm, privateKey, 256));
  const secret = await hmac(await hmac(bytes(keys.auth), [...shared]), [...ascii("WebPush: info\0"), ...bytes(keys.p256dh), ...sender, 1]);
  const both = await hmac(salt, [...secret]);
  const key = await crypto.subtle.importKey("raw", (await hmac(both, [...ascii("Content-Encoding: aes128gcm\0"), 1])).slice(0, 16), "AES-GCM", false, ["decrypt"]);
  const iv = (await hmac(both, [...ascii("Content-Encoding: nonce\0"), 1])).slice(0, 12);
  const open = new Uint8Array(await crypto.subtle.decrypt({ name: "AES-GCM", iv }, key, locked.slice(21 + size)));
  if (open.at(-1) !== 2) throw new Error("not the last record");
  return new TextDecoder().decode(open.slice(0, -1));
}
