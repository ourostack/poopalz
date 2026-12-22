import { base64url } from "./http";

const ALGORITHMS = {
  ES256: { key: { name: "ECDSA", namedCurve: "P-256" }, sign: { name: "ECDSA", hash: "SHA-256" } },
  RS256: { key: { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, sign: { name: "RSASSA-PKCS1-v1_5" } },
};

/** Signs claims with a PKCS#8 key: an Apple .p8 (ES256) or a Google service account's (RS256). */
export async function signJwt(alg: keyof typeof ALGORITHMS, kid: string | undefined, claims: object, pem: string): Promise<string> {
  const der = Uint8Array.from(atob(pem.replace(/-----[^-]+-----|\\n|\s/g, "")), (char) => char.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, ALGORITHMS[alg].key, false, ["sign"]);
  const encoder = new TextEncoder();
  const part = (value: object) => base64url(encoder.encode(JSON.stringify(value)));
  const unsigned = `${part({ alg, kid, typ: alg === "RS256" ? "JWT" : undefined })}.${part(claims)}`;
  // WebCrypto's ECDSA signature is the raw r||s a JWS wants.
  return `${unsigned}.${base64url(new Uint8Array(await crypto.subtle.sign(ALGORITHMS[alg].sign, key, encoder.encode(unsigned))))}`;
}
