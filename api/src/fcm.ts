import type { Env } from "./env";
import { signJwt } from "./jwt";
import type { PushMessage } from "./push";

const TOKEN_URL = "https://oauth2.googleapis.com/token";

interface ServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
}

let cached: { account: string; token: string; expiresAt: number } | undefined;

async function accessToken(account: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cached?.account === account.client_email && cached.expiresAt > now + 60) return cached.token;
  const claims = { iss: account.client_email, scope: "https://www.googleapis.com/auth/firebase.messaging", aud: TOKEN_URL, iat: now, exp: now + 3600 };
  const assertion = await signJwt("RS256", undefined, claims, account.private_key);
  const res = await fetch(TOKEN_URL, { method: "POST", body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }) });
  if (!res.ok) throw new Error(`token ${res.status}`);
  const { access_token, expires_in } = (await res.json()) as { access_token: string; expires_in: number };
  cached = { account: account.client_email, token: access_token, expiresAt: now + expires_in };
  return access_token;
}

/** FCM says a token is gone with a 404, or a 400 that blames the token. Any other 400 is a mistake in the message. */
async function isGone(res: Response): Promise<boolean> {
  if (res.status !== 400) return res.status === 404;
  const { error } = (await res.json()) as { error?: { details?: { fieldViolations?: { field?: string }[] }[] } };
  return Boolean(error?.details?.some((detail) => detail.fieldViolations?.some(({ field }) => field === "message.token")));
}

/** Sends one message to Android phones, and forgets those that are gone. Never throws; skipped without a key. */
export async function sendFcm(env: Env, tokens: string[], message: PushMessage): Promise<void> {
  if (!env.FCM_SERVICE_ACCOUNT || tokens.length === 0) return;
  let account: ServiceAccount;
  try {
    account = JSON.parse(env.FCM_SERVICE_ACCOUNT) as ServiceAccount;
  } catch {
    // The parser's own message quotes the secret.
    return console.error("fcm: FCM_SERVICE_ACCOUNT isn't JSON");
  }
  try {
    const authorization = `Bearer ${await accessToken(account)}`;
    const { aps, ...data } = message.payload;
    const android = { priority: "high", notification: { channel_id: aps["thread-id"] } };
    await Promise.all(
      tokens.map(async (token) => {
        try {
          const res = await fetch(`https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`, {
            method: "POST",
            headers: { authorization, "content-type": "application/json" },
            body: JSON.stringify({ message: { token, notification: aps.alert, data, android } }),
          });
          if (res.ok) return;
          if (await isGone(res)) await env.DB.prepare("DELETE FROM devices WHERE apns_token = ?1").bind(token).run();
          else console.error(`fcm: ${res.status}`);
        } catch (err) {
          console.error("fcm: send failed", err);
        }
      }),
    );
  } catch (err) {
    console.error("fcm: no access token", err);
  }
}
