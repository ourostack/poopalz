import { base64url } from "./http";
import type { Env } from "./env";
import lines from "../../Packages/PoopalzCore/Sources/PoopalzCore/Resources/lines.json";
import { DROP_EMOJI, type PooType } from "./types";

/** What pals get: a few silly lines per poo type, in the spirit of the 2016 app. The app shows the same file's before you send. */
const LINES: Record<PooType, string[]> = lines;

/**
 * What else pals do to each other. Everybody starts at the top of a list and works down it. Keep the emoji in every
 * reaction, and what to do next in every ask. The app never shows these, so they can change without a build.
 */
export const NEWS = {
  reaction: [
    "{name} {emoji} your 💩",
    "{emoji} {name} saw your 💩 and had to say something.",
    "Your 💩 got a {emoji} from {name}",
    "{emoji} {name} slid this under the door. It's about your 💩.",
    "The reviews are in for your 💩. {name} says {emoji}",
  ],
  picture: [
    "{name} made you something {emoji}",
    "{emoji} Your 💩 has inspired {name}. Come and see.",
    "🖼️ {name} hung a picture by your 💩. Come and look {emoji}",
    "{emoji} {name} slid a picture under the door. It's about your 💩.",
  ],
  pal: [
    "🙌 {name} said yes! You're a duo now. Somebody has to go first.",
    "🚪 {name} is in! You're pals now. Who's going first?",
    "🤝 It's official: you and {name} are poo pals.",
    "🎉 {name} is your pal now. They'll hear about your next one.",
  ],
  ask: [
    "👋 {name} wants to be your pal. Say yes in My Pals.",
    "🚪 Knock knock! It's {name}. Say yes in My Pals to be pals.",
    "🙋 {name} wants to be pals and hear about your next one. Say yes in My Pals.",
    "📬 You've got a pal request from {name}. Say yes in My Pals.",
  ],
} satisfies Record<string, string[]>;

function fill(all: string[], line: number, blanks: Record<string, string>): string {
  return all[line % all.length].replace(/\{(name|emoji)\}/g, (_, blank: string) => blanks[blank]);
}

/** The line the sender saw. */
export const dropLine = (name: string, type: PooType, line: number) => fill(LINES[type], line, { name });

/** Which list a push takes its line from. `line` is the one its sender saw, when they saw one. */
export interface Lines { kind: PooType | keyof typeof NEWS; line?: number }

export const linesIn = (kind: Lines["kind"]) => (kind in NEWS ? NEWS[kind as keyof typeof NEWS] : LINES[kind as PooType]).length;

export interface PushMessage {
  payload: Record<string, unknown>;
  collapseId?: string;
}

/** What a drop says: one of our lines, or the sender's own words. */
export interface Says { line: number; words?: string }

/**
 * `liveDropId` is the drop that opened the sender's loo, when that isn't their own. Older apps go there. Somebody's own
 * words always come under their name, so nobody can speak for somebody else.
 */
export function buildDropPush(senderName: string, type: PooType, dropId: string, { line, words }: Says, liveDropId?: string): PushMessage {
  return {
    payload: {
      aps: {
        alert: words ? { title: `${senderName} ${DROP_EMOJI[type]}`, body: words } : { title: "Poopalz", body: dropLine(senderName, type, line) },
        sound: "default",
        "thread-id": "drops",
      },
      kind: "drop",
      dropId,
      type,
      ...(liveDropId && { liveDropId }),
    },
  };
}

export function buildReactionPush(reactorName: string, emoji: string, dropId: string, kind: "reaction" | "picture", line: number): PushMessage {
  return {
    payload: {
      aps: {
        alert: { title: "Poopalz", body: fill(NEWS[kind], line, { name: reactorName, emoji }) },
        sound: "default",
        "thread-id": "reactions",
      },
      kind: "reaction",
      dropId,
      emoji,
    },
  };
}

/** `pal`: your invite worked, or they said yes, and you're pals. `ask`: someone who knows your handle wants in. */
export function buildPalPush(name: string, kind: "pal" | "ask", line: number): PushMessage {
  return { payload: { aps: { alert: { title: "Poopalz", body: fill(NEWS[kind], line, { name }) }, sound: "default", "thread-id": "pals" }, kind: "pal" } };
}

export interface Device {
  apns_token: string;
  environment: "sandbox" | "production";
}

export function apnsHost(environment: Device["environment"]): string {
  return environment === "production" ? "api.push.apple.com" : "api.sandbox.push.apple.com";
}

export function pushConfigured(env: Env): boolean {
  return Boolean(env.APNS_KEY_P8 && env.APNS_KEY_ID);
}

let cachedJwt: { key: string; token: string; issuedAt: number } | undefined;

/** Test hook: forget the cached provider token. */
export function resetJwtCache(): void {
  cachedJwt = undefined;
}

function pemToDer(pem: string): ArrayBuffer {
  const b64 = pem.replace(/-----[^-]+-----/g, "").replace(/\\n/g, "").replace(/\s+/g, "");
  const bin = atob(b64);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return bytes.buffer;
}

/** ES256 provider token. APNs wants it refreshed between 20 and 60 minutes; we reuse for 40. */
export async function providerToken(env: Env, nowSeconds = Math.floor(Date.now() / 1000)): Promise<string> {
  const teamId = env.APNS_TEAM_ID || "743GT2AJ24";
  const cacheKey = `${env.APNS_KEY_ID}:${teamId}`;
  if (cachedJwt && cachedJwt.key === cacheKey && nowSeconds - cachedJwt.issuedAt < 40 * 60) {
    return cachedJwt.token;
  }
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToDer(env.APNS_KEY_P8!),
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );
  const enc = new TextEncoder();
  const header = base64url(enc.encode(JSON.stringify({ alg: "ES256", kid: env.APNS_KEY_ID })));
  const claims = base64url(enc.encode(JSON.stringify({ iss: teamId, iat: nowSeconds })));
  const signingInput = `${header}.${claims}`;
  // WebCrypto returns the raw r||s signature, which is exactly what JWS ES256 wants.
  const sig = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, enc.encode(signingInput));
  const token = `${signingInput}.${base64url(new Uint8Array(sig))}`;
  cachedJwt = { key: cacheKey, token, issuedAt: nowSeconds };
  return token;
}

/**
 * Sends one message to each device and returns the tokens APNs accepted it for. Devices APNs reports as gone
 * (410, or 400 BadDeviceToken) are deleted. Never throws.
 */
export async function sendPush(env: Env, devices: Device[], message: PushMessage): Promise<Set<string>> {
  const reached = new Set<string>();
  if (!pushConfigured(env) || devices.length === 0) return reached;
  let jwt: string;
  try {
    jwt = await providerToken(env);
  } catch (err) {
    console.error("apns: could not sign provider token", err);
    return reached;
  }
  const body = JSON.stringify(message.payload);
  await Promise.all(
    devices.map(async (device) => {
      try {
        const headers: Record<string, string> = {
          authorization: `bearer ${jwt}`,
          "apns-topic": env.APNS_TOPIC || "com.poopalz.app",
          "apns-push-type": "alert",
          "apns-priority": "10",
          "content-type": "application/json",
        };
        if (message.collapseId) headers["apns-collapse-id"] = message.collapseId;
        const res = await fetch(`${env.APNS_RELAY || `https://${apnsHost(device.environment)}`}/3/device/${device.apns_token}`, {
          method: "POST",
          headers,
          body,
        });
        if (res.ok) {
          reached.add(device.apns_token);
          console.log(`apns: 200 ${message.payload.kind} to a ${device.environment} device`);
          return;
        }
        let reason = "";
        try {
          reason = ((await res.json()) as { reason?: string }).reason ?? "";
        } catch {
          // no body
        }
        if (res.status === 410 || reason === "BadDeviceToken" || reason === "Unregistered") {
          await env.DB.prepare("DELETE FROM devices WHERE apns_token = ?1").bind(device.apns_token).run();
          return;
        }
        console.error(`apns: ${res.status} ${reason} for ${device.environment} device`);
      } catch (err) {
        console.error("apns: send failed", err);
      }
    }),
  );
  return reached;
}
