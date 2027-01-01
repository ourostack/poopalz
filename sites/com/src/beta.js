// POST /api/beta: the TestFlight invite box. POST /api/waitlist: the Android list.
import { findGroup, inviteTester, AppleError } from "./asc.js";
import { markOpened } from "./invite.js";
import { join, readContact, validEmail } from "get-the-app";

export const APP_ID = "6849847138";
export const GROUP_NAME = "Poopalz Pals";

const json = (status, body, extra = {}) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store", ...extra } });

export const MESSAGES = {
  invited: "You're on the list! Apple will email your invite from TestFlight. While a new beta is in Apple's review, that email can take up to a day.",
  already: "You're already on the list. Look for the email from TestFlight, or tap the link in it again.",
  bad_email: "That email doesn't look right. Check it and try again.",
  bad_contact: "That doesn't look right. Check it. We can only text US and Canadian numbers so far, so anywhere else, use your email.",
  rate_limited: "Too many tries from here. Give it a minute, then try again.",
  not_open: "The beta opens soon. Try again in a little while.",
  apple_down: "TestFlight isn't answering right now. Try again in a few minutes.",
  bot: "Couldn't confirm you're human. Reload the page and try again.",
  bad_request: "Something went wrong with that request. Reload the page and try again.",
};

async function readBody(request) {
  const type = request.headers.get("content-type") || "";
  if (type.includes("application/json")) return await request.json();
  if (type.includes("form")) return Object.fromEntries(await request.formData());
  return null;
}

async function turnstileOk(env, token, ip) {
  if (!env.TURNSTILE_SECRET) return true; // Not configured: rely on the rate limit and honeypot.
  if (!token) return false;
  const res = await fetch("https://challenges.cloudflare.com/turnstile/v0/siteverify", {
    method: "POST",
    body: new URLSearchParams({ secret: env.TURNSTILE_SECRET, response: token, remoteip: ip || "" }),
  });
  const out = await res.json().catch(() => ({}));
  return out.success === true;
}

/** Reads and vets a form post: what `read` makes of it, or the `Response` that turns it away. */
async function readSignup(request, env, { thanks, read, bad }) {
  if (request.method !== "POST") return json(405, { status: "bad_request", message: MESSAGES.bad_request }, { allow: "POST" });
  const ip = request.headers.get("cf-connecting-ip") || "unknown";

  if (env.BETA_LIMITER) {
    const { success } = await env.BETA_LIMITER.limit({ key: ip });
    if (!success) return json(429, { status: "rate_limited", message: MESSAGES.rate_limited }, { "retry-after": "60" });
  }

  let body;
  try { body = await readBody(request); } catch { body = null; }
  if (!body || typeof body !== "object") return json(400, { status: "bad_request", message: MESSAGES.bad_request });

  // Honeypot: people never see or fill the "website" field. Pretend it worked.
  if (body.website) return json(200, thanks);

  const who = read(body);
  if (!who) return json(400, { status: "bad_email", message: bad });

  if (!(await turnstileOk(env, body["cf-turnstile-response"] || body.turnstile, ip))) {
    return json(403, { status: "bot", message: MESSAGES.bot });
  }

  return { who, invite: /^[A-Za-z0-9_-]{1,64}$/.exec(body.invite ?? "")?.[0]?.toLowerCase() ?? null };
}

/** Countries that share +1 but cost far more to text, and 900 numbers: the list behind `canText` in ourostack/app-services, which signs people in. */
const NOT_US_OR_CANADA = /^\+1(242|246|264|268|284|345|441|473|649|658|664|721|758|767|784|809|829|849|868|869|876|900)/;
/** An email address, or a number we can text: US and Canadian ones so far. */
const reachable = (contact) => (contact?.includes("@") || (contact?.startsWith("+1") && !NOT_US_OR_CANADA.test(contact)) ? contact : null);

/** The Android list. The answer is the same for someone who's already on it. */
export async function handleWaitlist(request, env) {
  const listed = (how, what) => ({ status: "invited", title: "You're on the list! 🙌", message: `We'll ${how} once, when Poopalz is on Android. Then we delete your ${what}.` });
  const signup = await readSignup(request, env, { thanks: listed("email you", "address"), read: (body) => reachable(readContact(body.contact, request.cf?.country)), bad: MESSAGES.bad_contact });
  if (signup instanceof Response) return signup;
  await Promise.all([join(env.DB, signup.who, signup.invite), markOpened(signup.invite, env)]);
  return json(200, signup.who.includes("@") ? listed(`email ${signup.who}`, "address") : listed(`text ${signup.who}`, "number"));
}

export async function handleBeta(request, env) {
  const read = (body) => { const email = String(body.email || "").trim().toLowerCase(); return validEmail(email) ? email : null; };
  const signup = await readSignup(request, env, { thanks: { status: "invited", message: MESSAGES.invited }, read, bad: MESSAGES.bad_email });
  if (signup instanceof Response) return signup;
  const email = signup.who;

  if (!env.ASC_KEY_ID || !env.ASC_ISSUER_ID || !env.ASC_PRIVATE_KEY) {
    return json(503, { status: "not_open", message: MESSAGES.not_open });
  }

  try {
    const group = await findGroup(env, env.ASC_APP_ID || APP_ID, env.BETA_GROUP_NAME || GROUP_NAME);
    if (!group) return json(503, { status: "not_open", message: MESSAGES.not_open });
    const result = await inviteTester(env, email, group.id);
    if (result === "bad_email") return json(400, { status: "bad_email", message: MESSAGES.bad_email });
    return json(200, { status: result, message: MESSAGES[result] });
  } catch (err) {
    console.error("beta invite failed", err instanceof AppleError ? err.status : "", err?.message);
    return json(502, { status: "apple_down", message: MESSAGES.apple_down });
  }
}

export function handleConfig(env) {
  return json(200, {
    turnstileSiteKey: env.TURNSTILE_SITEKEY || null,
  }, { "cache-control": "public, max-age=60" });
}
