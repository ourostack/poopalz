/**
 * What signing in needs from outside: checks an Apple or Google token, revokes Apple's when an account is deleted, and
 * makes emailed sign-in links. It stores nothing; signin.ts keeps the accounts, the hashes and the sessions.
 */

import { ApiError, base64url, sha256Hex } from "./http";
import { signJwt } from "./jwt";

const APPLE = "https://appleid.apple.com";
const encoder = new TextEncoder();

/** Who can vouch for a person: where their keys are, and how they name themselves in a token. */
export const PROVIDERS = {
  apple: { name: "Apple", keys: `${APPLE}/auth/keys`, issuers: [APPLE] },
  google: { name: "Google", keys: "https://www.googleapis.com/oauth2/v3/certs", issuers: ["https://accounts.google.com", "accounts.google.com"] },
};

export interface Identity {
  /** Their stable ID with the provider: match accounts by it, never by email. */
  sub: string;
  /** Only an address the provider answers for. Null when there is none, as Apple can send for a returning person. */
  email: string | null;
}

interface Jwk extends JsonWebKey {
  kid?: string;
}

function fromBase64Url(value: string): Uint8Array<ArrayBuffer> {
  return Uint8Array.from(atob(value.replace(/-/g, "+").replace(/_/g, "/")), (char) => char.charCodeAt(0));
}

function readJson(part: string, refuse: (code: string, status: number) => ApiError): Record<string, unknown> {
  try {
    const value: unknown = JSON.parse(new TextDecoder().decode(fromBase64Url(part)));
    if (value && typeof value === "object") return value as Record<string, unknown>;
  } catch {
    // Falls through: it isn't a token they made.
  }
  throw refuse("invalid_identity_token", 400);
}

/**
 * Checks an identity token: the provider's signature, the issuer, your app's client IDs, the expiry and the nonce, which
 * the app hashes before it asks. Ignore any email or name the app sends beside it, except as a suggested display name.
 */
export async function verifyIdentity(
  provider: (typeof PROVIDERS)[keyof typeof PROVIDERS],
  input: { identityToken: string; rawNonce: string },
  options: { clientIds: readonly string[]; fetcher?: typeof fetch; now?: Date },
): Promise<Identity> {
  // The code says why; the words are for the person.
  const refuse = (code: string, status = 401) => new ApiError(status, code, `${provider.name}'s sign-in didn't check out. Try again.`);
  const [head = "", body = "", signature = "", ...extra] = input.identityToken.split(".");
  if (extra.length) throw refuse("invalid_identity_token", 400);
  if (!input.rawNonce.trim()) throw refuse("invalid_nonce", 400);
  const header = readJson(head, refuse);
  const claims = readJson(body, refuse);
  if (header.alg !== "RS256" || typeof header.kid !== "string") {
    throw refuse("invalid_identity_token");
  }

  // Apple's key server has refused requests with no User-Agent, and workerd sends none of its own.
  const headers = { accept: "application/json", "user-agent": "poopalz-api" };
  const answer = await (options.fetcher ?? fetch)(provider.keys, { headers }).catch(() => null);
  if (!answer?.ok) throw new ApiError(502, "provider_unavailable", `${provider.name} isn't answering. Try again in a minute.`);
  const { keys = [] } = (await answer.json()) as { keys?: Jwk[] };
  const jwk = keys.find((key) => key.kid === header.kid && key.kty === "RSA");
  if (!jwk) throw refuse("invalid_identity_token");

  const algorithm = { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" };
  const key = await crypto.subtle.importKey("jwk", { kty: "RSA", n: jwk.n, e: jwk.e, alg: "RS256", ext: true }, algorithm, false, ["verify"]);
  let signed = false;
  try {
    signed = await crypto.subtle.verify(algorithm.name, key, fromBase64Url(signature), encoder.encode(`${head}.${body}`));
  } catch {
    // A signature that isn't base64 is a bad signature.
  }
  if (!signed) throw refuse("invalid_identity_token");

  const now = (options.now ?? new Date()).getTime() / 1000;
  if (!provider.issuers.includes(claims.iss as string)) throw refuse("invalid_issuer");
  const audiences = Array.isArray(claims.aud) ? claims.aud : [claims.aud];
  if (!audiences.some((aud) => options.clientIds.includes(aud as string))) {
    throw refuse("invalid_audience");
  }
  if (typeof claims.exp !== "number" || claims.exp <= now) {
    throw refuse("expired_identity_token");
  }
  if (typeof claims.iat === "number" && claims.iat > now + 300) {
    throw refuse("invalid_identity_token");
  }
  if (claims.nonce !== (await sha256Hex(input.rawNonce))) {
    throw refuse("invalid_nonce");
  }
  if (typeof claims.sub !== "string" || !claims.sub) {
    throw refuse("invalid_identity_token");
  }
  const yes = (value: unknown) => value === true || value === "true";
  const email = typeof claims.email === "string" && yes(claims.email_verified) ? normalizeEmail(claims.email) : null;
  // Apple's relay address isn't theirs. Google answers for its own mail and its Workspace domains, but checked any other
  // address only once, and it may have changed hands since.
  const theirs = provider === PROVIDERS.google ? Boolean(claims.hd) || email?.endsWith("@gmail.com") : !yes(claims.is_private_email);
  return { sub: claims.sub, email: theirs ? email : null };
}

export interface AppleSignInKey {
  teamId: string;
  keyId: string;
  /** The .p8 file's text. */
  privateKey: string;
  clientId: string;
}

async function appleForm(path: string, key: AppleSignInKey, fields: Record<string, string>, fetcher: typeof fetch): Promise<Response> {
  const iat = Math.floor(Date.now() / 1000);
  const claims = { iss: key.teamId, iat, exp: iat + 300, aud: APPLE, sub: key.clientId };
  const secret = await signJwt("ES256", key.keyId, claims, key.privateKey);
  return fetcher(`${APPLE}/auth/${path}`, {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded", "user-agent": "poopalz-api" },
    body: new URLSearchParams({ client_id: key.clientId, client_secret: secret, ...fields }).toString(),
  });
}

/**
 * Trades the authorization code from a sign-in, within five minutes, for the refresh token that deleting the account
 * needs. Null when Apple refuses it.
 */
export async function exchangeAppleCode(code: string, key: AppleSignInKey, fetcher: typeof fetch = fetch): Promise<string | null> {
  const answer = await appleForm("token", key, { grant_type: "authorization_code", code }, fetcher);
  if (!answer.ok) return null;
  return ((await answer.json()) as { refresh_token?: string }).refresh_token ?? null;
}

/** Ends the app's Sign in with Apple for this person, which Apple asks for when an account is deleted. */
export async function revokeAppleToken(refreshToken: string, key: AppleSignInKey, fetcher: typeof fetch = fetch): Promise<boolean> {
  const answer = await appleForm("revoke", key, { token: refreshToken, token_type_hint: "refresh_token" }, fetcher);
  return answer.ok;
}

/** A new random secret, for a session token or a link. Keep only its `sha256Hex`. */
export function newSecret(): string {
  return base64url(crypto.getRandomValues(new Uint8Array(32)));
}

export interface EmailLink {
  /** What to store: whoever reads your database can't sign in with it. */
  tokenHash: string;
  url: string;
  expiresAt: Date;
}

/**
 * An emailed sign-in link, `https://<host>/signin#<token>`, good for 15 minutes. The token follows the `#`, so browsers
 * never send it to a server. Delete the stored row in the same statement that reads it, so a link works once, and only
 * on a POST from the app: mail scanners open links.
 */
export async function createEmailLink(host: string, options: { minutes?: number; now?: Date } = {}): Promise<EmailLink> {
  const token = newSecret();
  const expiresAt = new Date((options.now ?? new Date()).getTime() + (options.minutes ?? 15) * 60_000);
  return { tokenHash: await sha256Hex(token), url: `https://${host}/signin#${token}`, expiresAt };
}

/** The address accounts are matched by, or null when it can't be one. */
export function normalizeEmail(typed: unknown): string | null {
  if (typeof typed !== "string") return null;
  const address = typed.trim().toLowerCase();
  return address.length <= 254 && /^[^@\s<>"]+@[^@\s<>".]+(\.[^@\s<>".]+)+$/.test(address) ? address : null;
}

/** The email itself, as text and as HTML that says the same thing. */
export function emailLinkMessage(app: string, link: Pick<EmailLink, "url">, minutes = 15): { subject: string; text: string; html: string } {
  const lines = [`Tap to sign in to ${app}:`, link.url, `It works once, for ${minutes} minutes. Didn't ask for it? Ignore this email and nothing happens.`];
  const escape = (value: string) => value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
  const [ask = "", url = "", note = ""] = lines.map(escape);
  return {
    subject: `Sign in to ${app}`,
    text: lines.join("\n\n"),
    html: `<div style="font:16px/1.5 system-ui,sans-serif"><p>${ask}</p><p><a href="${url}">Sign in to ${escape(app)}</a></p><p>${note}</p></div>`,
  };
}
