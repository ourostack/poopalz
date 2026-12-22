// POST /api/beta: the TestFlight invite box.
import { findGroup, inviteTester, AppleError } from "./asc.js";

export const APP_ID = "6849847138";
export const GROUP_NAME = "Poopalz Pals";

// Deliberately plain: one @, a dot in the domain, no spaces, sane lengths.
const EMAIL = /^[^\s@]{1,64}@[^\s@]{1,253}\.[^\s@]{2,63}$/;
export const validEmail = (e) => typeof e === "string" && e.length <= 254 && EMAIL.test(e);

const json = (status, body, extra = {}) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store", ...extra } });

export const MESSAGES = {
  invited: "You're on the list! Apple will email your invite from TestFlight. While a new beta is in Apple's review, that email can take up to a day.",
  already: "You're already on the list. Look for the email from TestFlight, or tap the link in it again.",
  bad_email: "That email doesn't look right. Check it and try again.",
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

/** Reads and vets a form post: `{ email, invite }`, or the `Response` that turns it away. */
async function readSignup(request, env, thanks) {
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

  const email = String(body.email || "").trim().toLowerCase();
  if (!validEmail(email)) return json(400, { status: "bad_email", message: MESSAGES.bad_email });

  if (!(await turnstileOk(env, body["cf-turnstile-response"] || body.turnstile, ip))) {
    return json(403, { status: "bot", message: MESSAGES.bot });
  }

  return { email, invite: /^[A-Za-z0-9_-]{1,64}$/.exec(body.invite ?? "")?.[0]?.toLowerCase() ?? null };
}

const LISTED = { status: "invited", title: "You're on the list! 🙌", message: "We'll email you once, when Poopalz is on Android. Then we delete your address." };

/** The Android list. The answer is the same for an address that's already on it. */
export async function handleWaitlist(request, env) {
  const signup = await readSignup(request, env, LISTED);
  if (signup instanceof Response) return signup;
  await env.DB.prepare("INSERT INTO waitlist (email, invite_code, created_at) VALUES (?1, ?2, ?3) ON CONFLICT (email) DO UPDATE SET invite_code = COALESCE(?2, invite_code)")
    .bind(signup.email, signup.invite, new Date().toISOString()).run();
  return json(200, LISTED);
}

export async function handleBeta(request, env) {
  const signup = await readSignup(request, env, { status: "invited", message: MESSAGES.invited });
  if (signup instanceof Response) return signup;
  const { email } = signup;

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
