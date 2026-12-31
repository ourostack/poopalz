import { base64url } from "./http";
import { addOne } from "./telemetry";
import type { Env } from "./env";
import { sendFcm } from "./fcm";
import type { PushKeys } from "./lock";
import { sendWeb } from "./webpush";
import lines from "../../Packages/PoopalzCore/Sources/PoopalzCore/Resources/lines.json";
import { DROP_EMOJI, type PooType } from "./types";

/** What pals get: a few silly lines per poo type, in the spirit of the 2016 app. The app shows the same file's before you send. */
const LINES: Record<PooType, string[]> = lines;

/**
 * What else pals do to each other. Everybody starts at the top of a list and works down it. Keep the emoji in every
 * reaction, and what to do next in every ask. Joke all you like, but say what the pal did in words they'd use for it:
 * asked about it, they should know what you mean. The app never shows these, so they can change without a build.
 */
export const NEWS = {
  reaction: [
    "{name} {emoji} your 💩",
    "{emoji} {name} saw your 💩 and had to react.",
    "Your 💩 got a {emoji} from {name}",
    "{emoji} {name} reacted to your 💩. You're famous.",
    "📬 Reaction delivery! {emoji} from {name}, for your 💩",
  ],
  picture: [
    "{name} reacted to your 💩 with a picture {emoji}",
    "{emoji} Your 💩 got a picture from {name}. Come and see.",
    "🖼️ {name} put a picture on your 💩. Come and look {emoji}",
    "{emoji} {name} saw your 💩 and one emoji wasn't enough. Come and see their picture.",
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
    "🧻 {name} wants to be one of your poo pals. Say yes in My Pals.",
    "📬 You've got a pal request from {name}. Say yes in My Pals.",
  ],
  // Never what the details are: we can't read them, and this shows on a lock screen.
  details: [
    "🥣 {name} shared some details about their 💩 with you. Come and see.",
    "🤫 {name} wants you to know how it went. It's on their 💩 in your feed.",
    "🥣 You're in {name}'s inner bowl! See how their 💩 went.",
    "📖 {name} is telling you how it really went. Come and see.",
  ],
  // One name or several.
  company: [
    "🚪 {name} came to keep you company.",
    "👋 {name} barged in on you! Come and say hi.",
    "🧻 {name} popped in to your loo.",
    "🪑 {name} pulled up a seat in your loo.",
  ],
  // Never who: we don't know who they sent it to. Their phone does, unless they sent it without picking anybody.
  opened: [
    "👀 Somebody opened your invite! It's marked in My Pals.",
    "📬 Your invite just got opened. Have a look in My Pals.",
    "🚪 Somebody's at the door! They opened your invite. Take a look in My Pals.",
  ],
  // Its title: who came and where, still true when they've gone again. One name or several. `LATE` goes under it. Never "too
  // late": people read that as somebody who didn't make it to the toilet in time.
  late: [
    "🚪 {name} popped into your loo",
    "👋 {name} came by your loo",
    "🧻 {name} turned up in your loo",
  ],
  signup: [
    "👋 Somebody you invited just signed up! You're pals once they say yes.",
    "🚪 Somebody you invited is here! You're pals once they say yes.",
  ],
} satisfies Record<string, string[]>;

/** Why you missed them, and what a tap does. It can't promise they're still there. */
export const LATE = "You'd already flushed! Tap to see if they're still in there.";

const put = (text: string, blanks: Record<string, string>) => text.replace(/\{(name|emoji)\}/g, (_, blank: string) => blanks[blank]);
const fill = (all: string[], line: number, blanks: Record<string, string>) => put(all[line % all.length], blanks);

/** A line as it's kept with the drop, before the sender's name goes in. */
export const ourLine = (type: PooType, line: number) => LINES[type][line % LINES[type].length];
export const named = (text: string, name: string) => put(text, { name });
/** The line the sender saw. */
export const dropLine = (name: string, type: PooType, line: number) => named(ourLine(type, line), name);

/** Which list a push takes its line from. A drop's is its sender's to pick, so it has none of these. */
export type News = keyof typeof NEWS;

const PARTIES: Record<number, string> = { 3: "It's a thing now!", 7: "A whole week!", 14: "Two weeks! Very regular.", 30: "A month! Doctors love you.", 100: "Call the papers!" };

export interface PushMessage {
  payload: Record<string, unknown>;
  /** A newer push with the same one takes its place. */
  collapseId?: string;
  /** When it stops being news, in ms, so Apple or Google doesn't hold it any longer for a phone that's off. */
  staleAt?: number;
  /** Their own words, when they're in it, and what it says instead if those have changed or gone before it goes. */
  theirs?: { words: string; without: { title: string; body: string } };
  /** What a reaction made their streak, to say it again if the reaction has changed before it goes. */
  streak?: number;
  /** What to count it as, each under `pushed_`. */
  counts: string[];
}

const listed = (names: string[]) => (names.length < 3 ? names.join(" and ") : `${names[0]} and ${names.length - 1} more`);

/** Your streak has just gone up with whoever this is about. In words, because "You + Sam 🔥 7" means little off its screen. */
const fired = (name: string, streak: number) => (streak > 1 ? `\n🔥 ${streak}-day streak with ${name}!${PARTIES[streak] ? ` ${PARTIES[streak]}` : ""}` : "");
const counted = (what: string, streak: number) => (streak > 1 ? [what, "streak"] : [what]);

/** What a drop says: one of our lines, or the sender's own words. */
export interface Says { line: number; words?: string }

/**
 * `liveDropId` is the drop that opened the sender's loo, when that isn't their own. Older apps go there. Somebody's own
 * words always come under their name, so nobody can speak for somebody else.
 * `too`: they went because you did, or came to sit with you, and `streak` is what that made it.
 */
export function buildDropPush(senderName: string, type: PooType, dropId: string, { line, words }: Says, { liveDropId, too = false, streak = 0 }: { liveDropId?: string; too?: boolean; streak?: number } = {}): PushMessage {
  const alert = (words?: string) => ({
    title: too ? `${senderName} is going too ${DROP_EMOJI[type]}` : words ? `${senderName} ${DROP_EMOJI[type]}` : "Poopalz",
    body: (words ?? dropLine(senderName, type, line)) + fired(senderName, streak),
  });
  return {
    counts: counted(too ? "drop_too" : "drop", streak),
    ...(words && { theirs: { words, without: alert() } }),
    payload: {
      aps: {
        alert: alert(words),
        sound: "default",
        "thread-id": "drops",
        // Holding it down offers a few reactions, in an app new enough to know this.
        category: "drop",
      },
      kind: "drop",
      dropId,
      type,
      ...(liveDropId && { liveDropId }),
    },
  };
}

export function buildReactionPush(reactorName: string, emoji: string, dropId: string, kind: "reaction" | "picture", line: number, streak = 0): PushMessage {
  return {
    counts: counted(kind, streak),
    streak,
    payload: {
      aps: {
        alert: { title: "Poopalz", body: fill(NEWS[kind], line, { name: reactorName, emoji }) + fired(reactorName, streak) },
        sound: "default",
        "thread-id": "reactions",
      },
      kind: "reaction",
      dropId,
      emoji,
    },
  };
}

/** What the idea board has for you. It goes to whoever sent an idea and whoever only wanted it, so it never says "your idea". */
const IDEAS = {
  answer: "💡 There's news on an idea you sent or wanted. Come and see.",
  // Another phone of theirs may not have the new version yet, so it doesn't say "now".
  in: "💡 Something you asked for is ready. Come and see.",
  update: "💡 Something you asked for is in the newest Poopalz. Update to get it.",
};

/** A tap opens the board. The same news twice shows once. */
export function buildIdeasPush(kind: "answer" | "in", update: boolean): PushMessage {
  const body = IDEAS[kind === "in" && update ? "update" : kind];
  return { counts: [], collapseId: `ideas-${kind}`, payload: { aps: { alert: { title: "Poopalz", body }, sound: "default", "thread-id": "ideas" }, kind: "ideas" } };
}

/** A pal has shown you how a drop of theirs went. A tap opens it in the feed. */
export function buildDetailsPush(name: string, dropId: string, line: number): PushMessage {
  return {
    counts: ["details"],
    collapseId: `details-${dropId}`,
    payload: { aps: { alert: { title: "Poopalz", body: fill(NEWS.details, line, { name }) }, sound: "default", "thread-id": "drops" }, kind: "details", dropId },
  };
}

/**
 * `pal`: your invite worked, or they said yes, and you're pals. `ask`: someone who knows your handle wants in. `signup`:
 * somebody you invited has an account. It never says who, and their yes takes its place.
 */
export function buildPalPush({ id, name }: { id: string; name: string }, kind: "pal" | "ask" | "signup", line: number): PushMessage {
  return { counts: [kind], collapseId: `pal-${id}`, payload: { aps: { alert: { title: "Poopalz", body: fill(NEWS[kind], line, { name }) }, sound: "default", "thread-id": "pals" }, kind: "pal" } };
}

/** Somebody opened an invite you made for one person. `invite` takes a tap to My Pals, in an app new enough to know it. */
export function buildOpenedPush(code: string, line: number): PushMessage {
  return {
    counts: ["opened"],
    collapseId: `invite-${code}`,
    payload: { aps: { alert: { title: "Poopalz", body: fill(NEWS.opened, line, {}) }, sound: "default", "thread-id": "pals" }, kind: "pal", invite: code },
  };
}

/**
 * Pals came into your loo while your phone was away. The one who has just done so is first, and the streak is with them. The app doesn't know this kind, so a tap opens it
 * where you left it, which is the loo. The next one in takes this one's place.
 */
export function buildCompanyPush(names: string[], dropId: string, line: number, streak = 0): PushMessage {
  return {
    counts: counted("company", streak),
    collapseId: `company-${dropId}`,
    payload: {
      aps: { alert: { title: "Poopalz", body: fill(NEWS.company, line, { name: listed(names) }) + fired(names[0], streak) }, sound: "default", "thread-id": "drops" },
      kind: "company",
      dropId,
    },
  };
}

/** Pals came in after somebody flushed, the newest first. A tap takes them back in. The next one in takes this one's place, and says all their names. */
export function buildLatePush(names: string[], dropId: string, line: number): PushMessage {
  return {
    counts: ["late"],
    collapseId: `late-${dropId}`,
    payload: { aps: { alert: { title: fill(NEWS.late, line, { name: listed(names) }), body: LATE }, sound: "default", "thread-id": "drops" }, kind: "late", dropId },
  };
}

export interface Device {
  /** An Android phone's is its Firebase token, and a browser's is the address its pushes go to. */
  apns_token: string;
  environment: "sandbox" | "production" | "fcm" | "web";
  /** What an Android phone's or a browser's pushes are locked with, as JSON. iPhones have none. */
  keys?: string | null;
}

export const keysOf = (device: Device) => JSON.parse(device.keys!) as PushKeys;

/** What goes inside the lock: what an iPhone gets, and as `tag` what a newer push takes the place of. */
export const inside = ({ payload, collapseId }: PushMessage) => JSON.stringify({ ...payload, tag: collapseId });

/** How many seconds to hold on to it for a phone that's off: until it's old news, or as long as `missed` keeps a push. */
export const keepFor = ({ staleAt }: PushMessage) => (staleAt === undefined ? 172_800 : Math.max(0, Math.floor((staleAt - Date.now()) / 1000)));

export function apnsHost(environment: Device["environment"]): string {
  return environment === "production" ? "api.push.apple.com" : "api.sandbox.push.apple.com";
}

const apnsConfigured = (env: Env) => Boolean(env.APNS_KEY_P8 && env.APNS_KEY_ID);

/** Whether we can push at all, or to this phone. */
export function pushConfigured(env: Env, device?: Device): boolean {
  const fcm = Boolean(env.FCM_SERVICE_ACCOUNT), web = Boolean(env.WEB_PUSH_KEY), apns = apnsConfigured(env);
  if (!device) return fcm || web || apns;
  return device.environment === "fcm" ? fcm : device.environment === "web" ? web : apns;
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

export async function signES256(key: CryptoKey, header: object, claims: object): Promise<string> {
  const enc = new TextEncoder();
  const unsigned = [header, claims].map((part) => base64url(enc.encode(JSON.stringify(part)))).join(".");
  // WebCrypto returns the raw r||s signature, which is exactly what JWS ES256 wants.
  const sig = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, enc.encode(unsigned));
  return `${unsigned}.${base64url(new Uint8Array(sig))}`;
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
  const token = await signES256(key, { alg: "ES256", kid: env.APNS_KEY_ID }, { iss: teamId, iat: nowSeconds });
  cachedJwt = { key: cacheKey, token, issuedAt: nowSeconds };
  return token;
}

/** How long to wait before each new try, in ms. With `PATIENCE` it all fits in the 30 seconds Cloudflare gives work after a response. `patience` is when to stop trying, so there's time left to save what didn't go. Tests make them nothing. */
export const pauses = { ms: [1000, 3000, 6000], patience: 24_000 };
/** How long Apple or Google gets to answer one try. */
export const PATIENCE = 3000;
const wait = (ms: number) => new Promise((done) => setTimeout(done, ms));

/** When work that starts now has to stop trying. */
export const patience = () => Date.now() + pauses.patience;

/** Tries `work` until it doesn't throw, and gives up after the last pause or at `until`. It has to be safe to do twice. */
export async function again<T>(work: () => Promise<T>, until = Infinity): Promise<T> {
  for (const pause of pauses.ms) {
    if (Date.now() + pause > until) break;
    try {
      return await work();
    } catch (err) {
      console.error("trying again", err);
      await wait(pause);
    }
  }
  return work();
}

/** Gives up waiting for the database at `until`, or in half a second if that's gone, so there's time left to put things somewhere safe. */
export async function inTime<T>(until: number, work: () => Promise<T>): Promise<T> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const tooLong = new Promise<never>((_, fail) => { timer = setTimeout(() => fail(new Error("the database took too long")), Math.max(until - Date.now(), 500)); });
  try {
    return await Promise.race([work(), tooLong]);
  } finally {
    clearTimeout(timer);
  }
}

/**
 * What came of a push to one phone or browser. `gone`: the app isn't there any more, or its pings are off. `refused`: Apple or Google
 * should have taken it, so something of ours is wrong. `no_answer`: they were busy or couldn't be reached, however often we tried.
 */
export type Answer = "reached" | "gone" | "refused" | "no_answer";

/**
 * Sends one message to each iPhone, Android phone and browser, and returns what came of each, by token. One that got no answer
 * is tried again. Never throws.
 */
export async function sendPush(env: Env, devices: Device[], message: PushMessage, until = patience()): Promise<Map<string, Answer>> {
  // A try whose answer got lost may have been taken. With the same id, the next one takes its place on the phone.
  const same = { ...message, collapseId: message.collapseId ?? crypto.randomUUID() };
  const send = async (to: Device[]) => {
    const { fcm = [], web = [], iPhones = [] } = Object.groupBy(to, ({ environment }) => (environment === "fcm" || environment === "web" ? environment : "iPhones"));
    const all = await Promise.all([sendApns(env, iPhones, same, until), sendFcm(env, fcm, same, until), sendWeb(env, web, same, until)]);
    return all.flatMap((answers) => [...answers]);
  };
  const answers = new Map(await send(devices));
  for (const pause of pauses.ms) {
    const left = devices.filter((device) => answers.get(device.apns_token) === "no_answer");
    if (left.length === 0 || Date.now() + pause + PATIENCE > until) break;
    await wait(pause);
    for (const [token, answer] of await send(left)) answers.set(token, answer);
  }
  await countRefused(env, answers);
  return answers;
}

/** Tries each iPhone once. Those APNs reports as gone (410, or 400 BadDeviceToken) are deleted. Never throws. */
async function sendApns(env: Env, devices: Device[], message: PushMessage & { collapseId: string }, until: number): Promise<Map<string, Answer>> {
  const answers = new Map<string, Answer>();
  if (!apnsConfigured(env) || devices.length === 0) return answers;
  let jwt: string;
  try {
    jwt = await providerToken(env);
  } catch (err) {
    console.error("apns: could not sign provider token", err);
    for (const device of devices) answers.set(device.apns_token, "refused");
    return answers;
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
          "apns-collapse-id": message.collapseId,
          ...(message.staleAt === undefined ? {} : { "apns-expiration": String(Math.floor(message.staleAt / 1000)) }),
        };
        const res = await fetch(`${env.APNS_RELAY || `https://${apnsHost(device.environment)}`}/3/device/${device.apns_token}`, {
          method: "POST",
          headers,
          body,
          signal: AbortSignal.timeout(PATIENCE),
        });
        if (res.ok) {
          answers.set(device.apns_token, "reached");
          console.log(`apns: 200 ${message.payload.kind} to a ${device.environment} device`);
          return;
        }
        let reason = "";
        try {
          reason = ((await res.json()) as { reason?: string }).reason ?? "";
        } catch {
          // no body
        }
        const gone = res.status === 410 || reason === "Unregistered";
        answers.set(device.apns_token, gone ? "gone" : res.status === 429 || res.status >= 500 ? "no_answer" : "refused");
        if (!gone) console.error(`apns: ${res.status} ${reason} for ${device.environment} device`);
        // A bad token is one of ours sent to the wrong place, so it counts as refused, and it's no use again either.
        if (gone || reason === "BadDeviceToken") {
          await again(() => env.DB.prepare("DELETE FROM devices WHERE apns_token = ?1").bind(device.apns_token).run(), until);
        }
      } catch (err) {
        console.error("apns: send failed", err);
        if (!answers.has(device.apns_token)) answers.set(device.apns_token, "no_answer");
      }
    }),
  );
  return answers;
}

/** Every push Apple or Google should have taken and didn't, whatever it was for. The daily canary opens an issue for one. */
async function countRefused(env: Env, answers: Map<string, Answer>): Promise<void> {
  const refused = [...answers.values()].filter((one) => one === "refused").length;
  if (refused > 0) await addOne(env.DB, "push_refused", "api", refused).catch((err) => console.error("push: could not count a refusal", err));
}
