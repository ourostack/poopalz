import type { Env } from "./env";
import { base64url } from "./http";
import { fromBase64url, lock } from "./lock";
import { PATIENCE, again, inside, keepFor, keysOf, signES256, type Answer, type Device, type PushMessage } from "./push";

/** The push services of Chrome and its kin, Safari, Firefox and Edge. We send to no other address somebody gives us. */
const SERVICES = /^fcm\.googleapis\.com$|\.(?:push\.apple|push\.services\.mozilla|notify\.windows)\.com$/;

/** Where a browser's pushes go, when it's a push service's address. */
export function readEndpoint(value: unknown): string | undefined {
  if (typeof value !== "string" || value.length > 2048 || !URL.canParse(value)) return undefined;
  const url = new URL(value);
  // It's never sent, so with it one browser could be here many times.
  url.hash = "";
  return url.protocol === "https:" && !url.port && !url.username && !url.password && SERVICES.test(url.hostname) ? url.href : undefined;
}

const tickets = new Map<string, { value: string; until: number }>();

/** Shows a push service that it's us, with the key that the browser was told of when it said yes. */
async function ticket(secret: string, service: string): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const name = `${service} ${secret}`;
  const had = tickets.get(name);
  if (had && had.until > now) return had.value;
  const jwk = JSON.parse(secret) as { x: string; y: string; d: string };
  const key = await crypto.subtle.importKey("jwk", { kty: "EC", crv: "P-256", x: jwk.x, y: jwk.y, d: jwk.d }, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  // They take one for a day at most.
  const token = await signES256(key, { typ: "JWT", alg: "ES256" }, { aud: service, exp: now + 12 * 3600, sub: "https://poopalz.com" });
  const value = `vapid t=${token}, k=${base64url(Uint8Array.of(4, ...fromBase64url(jwk.x), ...fromBase64url(jwk.y)))}`;
  tickets.set(name, { value, until: now + 11 * 3600 });
  return value;
}

/** Tries each browser once and returns what came of each, by its address. Browsers that are gone are deleted. Never throws. */
export async function sendWeb(env: Env, browsers: Device[], message: PushMessage, until: number): Promise<Map<string, Answer>> {
  const answers = new Map<string, Answer>();
  const secret = env.WEB_PUSH_KEY;
  if (!secret) return answers;
  await Promise.all(browsers.map(async (browser) => {
    const endpoint = browser.apns_token;
    let authorization: string, body: Uint8Array;
    try {
      authorization = await ticket(secret, new URL(endpoint).origin);
      body = await lock(keysOf(browser), inside(message));
    } catch {
      // What went wrong can quote the secret.
      console.error("web push: could not sign or lock it");
      answers.set(endpoint, "refused");
      return;
    }
    try {
      const res = await fetch(endpoint, {
        method: "POST",
        redirect: "manual",
        signal: AbortSignal.timeout(PATIENCE),
        headers: { authorization, "content-encoding": "aes128gcm", "content-type": "application/octet-stream", ttl: String(keepFor(message)), urgency: "high" },
        body,
      });
      if (res.ok) {
        answers.set(endpoint, "reached");
        console.log(`web push: ${res.status} ${message.payload.kind}`);
      } else if (res.status === 404 || res.status === 410) {
        answers.set(endpoint, "gone");
        await again(() => env.DB.prepare("DELETE FROM devices WHERE apns_token = ?1").bind(endpoint).run(), until);
      } else {
        answers.set(endpoint, res.status === 429 || res.status >= 500 ? "no_answer" : "refused");
        console.error(`web push: ${res.status} from ${new URL(endpoint).hostname}`);
      }
    } catch (err) {
      console.error("web push: send failed", err);
      if (!answers.has(endpoint)) answers.set(endpoint, "no_answer");
    }
  }));
  return answers;
}
