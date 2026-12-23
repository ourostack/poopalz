/**
 * Signing in by phone number or email, from one field. Works out which one was typed, makes the one-time code and the
 * link that go to it, and writes the email or sends the text. It stores nothing and names no app, so another Worker can
 * take this file as it is, with the helpers it imports from http.ts. signin.ts keeps the hashes.
 */

import { ApiError, base64url, hmacHex, sha256Hex } from "./http";

export interface Contact {
  kind: "email" | "phone";
  /** The one spelling accounts are matched by: a lower-case address, or a number like +15550100123. */
  address: string;
}

/** The address accounts are matched by, or null when it can't be one. */
export function normalizeEmail(typed: unknown): string | null {
  if (typeof typed !== "string") return null;
  const address = typed.trim().toLowerCase();
  return address.length <= 254 && /^[^@\s<>"]+@[^@\s<>".]+(\.[^@\s<>".]+)+$/.test(address) ? address : null;
}

/** The number accounts are matched by. Without a country code it's a US or Canadian one. Null when it can't be one. */
export function normalizePhone(typed: unknown): string | null {
  if (typeof typed !== "string") return null;
  // Contacts apps can wrap a number in invisible direction marks, and write "+44 (0)20" for +44 20.
  const text = typed.replace(/\p{Cf}/gu, "").trim();
  if (!/^\+?[\d\s().\-\u2010-\u2015]+$/.test(text)) return null;
  const abroad = /^(\+|00)/.test(text);
  const digits = (abroad ? text.replace("(0)", "").replace(/^00/, "") : text).replace(/\D/g, "");
  if (abroad && !digits.startsWith("1")) return /^[2-9]\d{7,14}$/.test(digits) ? `+${digits}` : null;
  const american = /^1?([2-9]\d{2}[2-9]\d{6})$/.exec(digits)?.[1];
  return american ? `+1${american}` : null;
}

/** What was typed, as an email address when it has an @ and a phone number otherwise. Null when it's neither. */
export function readContact(typed: unknown): Contact | null {
  const kind = typeof typed === "string" && typed.includes("@") ? "email" : "phone";
  const address = kind === "email" ? normalizeEmail(typed) : normalizePhone(typed);
  return address ? { kind, address } : null;
}

/** Countries that share +1 but cost far more to text, and premium 900 numbers. */
const NOT_US_OR_CANADA = /^\+1(242|246|264|268|284|345|441|473|649|658|664|721|758|767|784|809|829|849|868|869|876|900)/;

/** US and Canadian numbers only: texting the whole world invites people who earn a share of each text to run up a bill. */
export const canText = (phone: string): boolean => phone.startsWith("+1") && !NOT_US_OR_CANADA.test(phone);

/** A new random secret, for a session token or a link. Keep only its `sha256Hex`. */
export function newSecret(): string {
  return base64url(crypto.getRandomValues(new Uint8Array(32)));
}

export interface SignInMessage {
  /** Six digits, for typing or autofill. */
  code: string;
  /** The secret in the link, for wording that writes the rest of the link itself. */
  token: string;
  /** `https://<host>/signin#<token>`. The token follows the `#`, so browsers never send it to a server. */
  url: string;
  /** What to store: whoever reads your database can't sign in with either. */
  codeHash: string;
  tokenHash: string;
  expiresAt: Date;
}

/**
 * The code's hash, tied to the phone that asked by its `challenge`. Six digits are quick to guess from a plain hash, so
 * it's made under `secret`, which must not be in the database.
 */
export const hashCode = (secret: string, code: string, challenge: string): Promise<string> => hmacHex(secret, `sign-in code:${challenge}:${code}`);

/**
 * A code and a link that sign in the same person, good for 15 minutes. Store both hashes in one row and delete it in the
 * statement that reads it, so using either one spends both. Take them only on a POST from the app: mail scanners open
 * links. Count tries at the code before checking it.
 */
export async function createSignIn(host: string, secret: string, challenge: string, options: { minutes?: number; now?: Date } = {}): Promise<SignInMessage> {
  const token = newSecret();
  const code = String(crypto.getRandomValues(new Uint32Array(1))[0] % 1_000_000).padStart(6, "0");
  const expiresAt = new Date((options.now ?? new Date()).getTime() + (options.minutes ?? 15) * 60_000);
  return { code, token, url: `https://${host}/signin#${token}`, codeHash: await hashCode(secret, code, challenge), tokenHash: await sha256Hex(token), expiresAt };
}

/**
 * The email, as text and as HTML that says the same thing. "code" beside the digits is what Mail's autofill looks for.
 * Without a code it's only the link.
 */
export function signInEmail(app: string, message: { code?: string; url: string }, minutes = 15): { subject: string; text: string; html: string } {
  const escape = (value: string) => value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
  if (!message.code) {
    const lead = `Tap this link on the phone you're signing in on:`;
    const note = `It works once, for ${minutes} minutes. Didn't ask to sign in? Ignore this email and nothing happens.`;
    return {
      subject: `Sign in to ${app}`,
      text: [lead, message.url, note].join("\n\n"),
      html: `<div style="font:16px/1.5 system-ui,sans-serif"><p>${escape(lead)}</p><p><a href="${escape(message.url)}">Sign in to ${escape(app)}</a></p><p>${escape(note)}</p></div>`,
    };
  }
  const subject = `${message.code} is your ${app} code`;
  const tap = "Or tap this link on the phone you're signing in on:";
  const note = `Either one works once, for ${minutes} minutes. Never share the code: nobody from ${app} will ask for it. Didn't ask to sign in? Ignore this email and nothing happens.`;
  return {
    subject,
    text: [`${subject}.`, tap, message.url, note].join("\n\n"),
    html: `<div style="font:16px/1.5 system-ui,sans-serif"><p>Your ${escape(app)} code is</p><p style="font-size:32px;font-weight:700;letter-spacing:4px;margin:0">${message.code}</p><p>${escape(tap)}</p><p><a href="${escape(message.url)}">Sign in to ${escape(app)}</a></p><p>${escape(note)}</p></div>`,
  };
}

/** Twilio Verify, which texts from Twilio's own registered senders, so an app needs no number of its own. */
export interface TextSender {
  /** A restricted API key that may only create and update verifications. */
  keySid: string;
  keySecret: string;
  serviceSid: string;
  /** The wording. Twilio has to approve each one, so it's chosen by ID. */
  templateSid?: string;
  /** Wording with the link too, used instead once Twilio approves it. Twilio named the variable that ends its link `my_custom`. */
  linkTemplateSid?: string;
}

const verify = (sender: TextSender, path: string, fields: Record<string, string>, fetcher: typeof fetch) =>
  fetcher(`https://verify.twilio.com/v2/Services/${sender.serviceSid}/Verifications${path}`, {
    method: "POST",
    headers: { authorization: `Basic ${btoa(`${sender.keySid}:${sender.keySecret}`)}`, "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams(fields).toString(),
  });

/** What Twilio says when the number is the trouble: not a real one, a landline, a country it won't text, or fraud. */
const BAD_NUMBER = [21211, 21408, 21610, 21614, 60200, 60205, 60220, 60410, 60605];
const TOO_MANY = 60203;

/** Texts our own code to a number, and the link when there is approved wording for it. */
export async function textCode(sender: TextSender, to: string, { code, token }: Pick<SignInMessage, "code" | "token">, fetcher: typeof fetch = fetch): Promise<void> {
  const fields: Record<string, string> = { To: to, Channel: "sms", CustomCode: code };
  if (sender.linkTemplateSid) {
    fields.TemplateSid = sender.linkTemplateSid;
    fields.TemplateCustomSubstitutions = JSON.stringify({ my_custom: token });
  } else if (sender.templateSid) fields.TemplateSid = sender.templateSid;
  // Twilio keeps an unused code open for ten minutes, and can send that one again instead of ours. Closing it first makes
  // this the code they get. It answers 404 when there was none.
  await verify(sender, `/${encodeURIComponent(to)}`, { Status: "canceled" }, fetcher).catch(() => null);
  const answer = await verify(sender, "", fields, fetcher).catch(() => null);
  if (answer?.ok) return;
  const { code: why = 0 } = ((await answer?.json().catch(() => null)) ?? {}) as { code?: number };
  if (why === TOO_MANY) throw new ApiError(429, "rate_limited", "That number has had a lot of codes. Wait ten minutes, or use your email.");
  if (BAD_NUMBER.includes(why)) throw new ApiError(400, "cannot_text", "We can't text that number. Check it, or use your email.");
  console.error("sign-in text failed", answer?.status ?? "no answer", why);
  throw new ApiError(502, "text_failed", "That text didn't go out. Try again, or use your email.");
}

/** Tells Twilio the code was used, which is how it spots routes that lose texts and numbers that only cost money. */
export async function reportTextUsed(sender: TextSender, to: string, fetcher: typeof fetch = fetch): Promise<void> {
  const answer = await verify(sender, `/${encodeURIComponent(to)}`, { Status: "approved" }, fetcher);
  if (!answer.ok) console.error("Twilio didn't take the news that a code was used", answer.status);
}
