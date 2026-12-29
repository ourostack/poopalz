import type { Env } from "./env";
import { base64url } from "./http";
import { PATIENCE, again, inTime, type Answer, type PushMessage } from "./push";

const TOKEN_URL = "https://oauth2.googleapis.com/token";

interface ServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
}

let cached: { account: string; token: string; expiresAt: number } | undefined;

/** Google is having trouble, which passes. */
const isBusy = (status: number) => status === 429 || status >= 500;
class NoAnswer extends Error {}

/** Trades a claim signed with the service account's key for a token that sends for an hour. */
async function accessToken(account: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cached?.account === account.client_email && cached.expiresAt > now + 60) return cached.token;
  const pem = account.private_key.replace(/-----[^-]+-----|\\n|\s/g, "");
  const algorithm = { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" };
  const key = await crypto.subtle.importKey("pkcs8", Uint8Array.from(atob(pem), (char) => char.charCodeAt(0)), algorithm, false, ["sign"]);
  const encoder = new TextEncoder();
  const part = (value: object) => base64url(encoder.encode(JSON.stringify(value)));
  const claims = { iss: account.client_email, scope: "https://www.googleapis.com/auth/firebase.messaging", aud: TOKEN_URL, iat: now, exp: now + 3600 };
  const unsigned = `${part({ alg: "RS256", typ: "JWT" })}.${part(claims)}`;
  const signature = await crypto.subtle.sign(algorithm.name, key, encoder.encode(unsigned));
  const assertion = `${unsigned}.${base64url(new Uint8Array(signature))}`;
  const res = await fetch(TOKEN_URL, { method: "POST", signal: AbortSignal.timeout(PATIENCE), body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }) })
    .catch((err) => { throw new NoAnswer(String(err)); });
  if (isBusy(res.status)) throw new NoAnswer(`token ${res.status}`);
  if (!res.ok) throw new Error(`token ${res.status}`);
  const { access_token, expires_in } = (await res.json()) as { access_token: string; expires_in: number };
  cached = { account: account.client_email, token: access_token, expiresAt: now + expires_in };
  return access_token;
}

interface Refusal {
  error?: { message?: string; details?: { errorCode?: string; fieldViolations?: { field?: string }[] }[] };
}

/**
 * Google says a phone is gone with a 404 that calls it unregistered, or a 400 that blames the token, in either of the
 * two ways its docs show. Any other 404 or 400 is a mistake of ours, and says nothing about the phone.
 */
async function isGone(res: Response): Promise<boolean> {
  if (res.status !== 404 && res.status !== 400) return false;
  const { error } = (await res.json().catch(() => ({}))) as Refusal;
  const isCalled = (code: string) => Boolean(error?.details?.some((detail) => detail.errorCode === code));
  if (res.status === 404) return isCalled("UNREGISTERED");
  return Boolean(error?.details?.some((detail) => detail.fieldViolations?.some(({ field }) => field === "message.token")))
    || (isCalled("INVALID_ARGUMENT") && /registration token/i.test(error?.message ?? ""));
}

/** What an iPhone gets, as Android shows it: `thread-id` is the notification channel, and everything beside `aps` is data for a tap. */
function forAndroid(token: string, { payload, collapseId, staleAt }: PushMessage): object {
  const { aps, ...data } = payload as { aps: { alert: { title: string; body: string }; "thread-id": string }; [key: string]: unknown };
  return {
    token,
    notification: aps.alert,
    data,
    // Kept for a phone that's off until it's old news, or as long as `missed` keeps a push. A tag makes a newer one take the older one's place.
    android: { priority: "high", ttl: `${staleAt === undefined ? 172_800 : Math.max(0, Math.floor((staleAt - Date.now()) / 1000))}s`, notification: { channel_id: aps["thread-id"], ...(collapseId && { tag: collapseId }) } },
  };
}

/**
 * Tries each Android phone once and returns what came of each, by token. Phones Google says are gone are deleted.
 * Never throws.
 */
export async function sendFcm(env: Env, tokens: string[], message: PushMessage, until: number): Promise<Map<string, Answer>> {
  const answers = new Map<string, Answer>();
  if (!env.FCM_SERVICE_ACCOUNT || tokens.length === 0) return answers;
  const all = (answer: Answer) => new Map(tokens.map((token) => [token, answer]));
  let account: ServiceAccount;
  try {
    account = JSON.parse(env.FCM_SERVICE_ACCOUNT) as ServiceAccount;
  } catch {
    // The parser's own message quotes the secret.
    console.error("fcm: FCM_SERVICE_ACCOUNT isn't JSON");
    return all("refused");
  }
  let authorization: string;
  try {
    authorization = `Bearer ${await accessToken(account)}`;
  } catch (err) {
    console.error("fcm: no access token", err);
    return all(err instanceof NoAnswer ? "no_answer" : "refused");
  }
  await Promise.all(
    tokens.map(async (token) => {
      try {
        const res = await fetch(`https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`, {
          method: "POST",
          signal: AbortSignal.timeout(PATIENCE),
          headers: { authorization, "content-type": "application/json" },
          body: JSON.stringify({ message: forAndroid(token, message) }),
        });
        if (res.ok) {
          answers.set(token, "reached");
          console.log(`fcm: 200 ${message.payload.kind}`);
        } else if (await isGone(res)) {
          answers.set(token, "gone");
          await inTime(until, () => again(() => env.DB.prepare("DELETE FROM devices WHERE apns_token = ?1").bind(token).run(), until));
        } else {
          answers.set(token, isBusy(res.status) ? "no_answer" : "refused");
          // It may have been taken back early, so the next push asks for a new one.
          if (res.status === 401) cached = undefined;
          console.error(`fcm: ${res.status}`);
        }
      } catch (err) {
        console.error("fcm: send failed", err);
        if (!answers.has(token)) answers.set(token, "no_answer");
      }
    }),
  );
  return answers;
}
