import { test, beforeEach } from "node:test";
import assert from "node:assert/strict";
import worker from "../src/index.js";

const env = { APP_BUNDLE_ID: "com.poopalz.app", PUBLIC_TESTFLIGHT_URL: "https://testflight.apple.com/join/abc" };
const IPHONE = "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X)";
const ANDROID = "Mozilla/5.0 (Linux; Android 16; Pixel 10)";
const MAC = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)";
let after;
const get = async (query, agent, extra = {}, hint) => {
  const res = await worker.fetch(new Request(`https://poopalz.com/get${query}`, { headers: { "user-agent": agent, ...(hint && { "sec-ch-ua-platform": hint }) } }), { ...env, ...extra }, { waitUntil: (work) => { after = work; } });
  await after;
  assert.equal(res.status, 302);
  assert.equal(res.headers.get("cache-control"), "no-store");
  return res.headers.get("location");
};
const apple = (answer) => { globalThis.fetch = async () => { if (answer instanceof Error) throw answer; return Response.json(answer); }; };
const live = { results: [{ trackId: 42 }] };

beforeEach(() => { apple({ results: [] }); delete globalThis.caches; });

test("iPhone: TestFlight until the App Store has it, then the App Store", async () => {
  assert.equal(await get("", IPHONE), env.PUBLIC_TESTFLIGHT_URL);
  apple(live);
  assert.equal(await get("", IPHONE), "https://apps.apple.com/app/id42");
});

test("tapping Get Poopalz marks the invite opened, and a visit without one touches nothing", async () => {
  const opened = [];
  const INVITES = { opened: async (code) => { opened.push(code); } };
  await get("", IPHONE, { INVITES });
  assert.deepEqual(opened, []);
  await get("?invite=K7QP2XWM&go=1", IPHONE, { INVITES });
  assert.deepEqual(opened, ["k7qp2xwm"]);
  await get("?invite=K7QP2XWM", ANDROID, { INVITES });
  assert.equal(opened.length, 1, "without a Play listing, only joining the list counts");
  await get("?invite=K7QP2XWM&go=1", IPHONE, { INVITES: { opened: async () => { throw new Error("down"); } } });
});

test("a link preview, a crawler or a browser loading ahead doesn't open an invite", async () => {
  const opened = [];
  const ask = async (path, init) => {
    const waiting = [];
    const DB = { prepare: () => ({ bind: () => ({ first: async () => null }) }) };
    await worker.fetch(new Request(`https://poopalz.com${path}`, init), { ...env, DB, INVITES: { opened: async (code) => { opened.push(code); } } }, { waitUntil: (work) => { waiting.push(work); } });
    await Promise.all(waiting);
  };
  // What Messages sends for a preview.
  const messages = `${MAC} AppleWebKit/601.2.4 (KHTML, like Gecko) Version/9.0.1 Safari/601.2.4 facebookexternalhit/1.1 Facebot Twitterbot/1.0`;
  const link = "/get?invite=k7qp2xwm&go=1";
  for (const agent of [messages, "Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)", "Slackbot-LinkExpanding 1.0 (+https://api.slack.com/robots)"]) await ask(link, { headers: { "user-agent": agent } });
  await ask(link, { method: "HEAD", headers: { "user-agent": IPHONE } });
  await ask(link, { headers: { "user-agent": IPHONE, "sec-purpose": "prefetch;prerender" } });
  assert.deepEqual(opened, []);
  await ask(link, { headers: { "user-agent": `${ANDROID.replace("Pixel 10", "CUBOT NOTE 50 Build/1")} Chrome/140.0` } });
  assert.deepEqual(opened, ["k7qp2xwm"]);
});

test("Apple not answering: the last App Store page it gave, or TestFlight", async () => {
  apple(new Error("down"));
  assert.equal(await get("", IPHONE), env.PUBLIC_TESTFLIGHT_URL);
  const kept = new Map();
  globalThis.caches = { default: { put: async (k, v) => kept.set(k.url, v), match: async (k) => kept.get(k.url) } };
  apple(live);
  await get("", IPHONE);
  apple(new Error("down"));
  assert.equal(await get("", IPHONE), "https://apps.apple.com/app/id42");
});

test("Android: the list until there's a Play listing, and the invite comes along", async () => {
  assert.equal(await get("", ANDROID), "/android");
  assert.equal(await get("?go=1", ANDROID), "/android");
  assert.equal(await get("?invite=k7qp2xwm&go=1", ANDROID), "/p/k7qp2xwm");
});

test("Android with a Play listing: the invite's page first, and Google never gets the code", async () => {
  const opened = [];
  const live = { PLAY_PACKAGE: "com.poopalz.app", INVITES: { opened: async (code) => { opened.push(code); } } };
  const play = "https://play.google.com/store/apps/details?id=com.poopalz.app#get";
  assert.equal(await get("", ANDROID, live), play);
  assert.equal(await get("?invite=k7qp2xwm", ANDROID, live), "https://poopalz.com/p/k7qp2xwm");
  assert.equal(await get("?invite=//evil.example", ANDROID, live), "https://poopalz.com/p/%2F%2Fevil.example");
  assert.deepEqual(opened, [], "seeing the page isn't opening the invite yet");
  assert.equal(await get("?invite=k7qp2xwm&go=1", ANDROID, live), play);
  assert.deepEqual(opened, ["k7qp2xwm"]);
  const list = async (query) => (await worker.fetch(new Request(`https://poopalz.com/android${query}`), { ...env, ...live }, {})).headers.get("location");
  assert.equal(await list(""), play);
  assert.equal(await list("?invite=k7qp2xwm"), "https://poopalz.com/p/k7qp2xwm");
});

test("an invite goes by its page first, and that page's button goes on to the store", async () => {
  assert.equal(await get("?invite=k7qp2xwm", IPHONE), "/p/k7qp2xwm");
  assert.equal(await get("?invite=k7qp2xwm&go=1", IPHONE), env.PUBLIC_TESTFLIGHT_URL);
  assert.equal(await get("?invite=//evil.example", IPHONE), env.PUBLIC_TESTFLIGHT_URL);
});

test("a computer gets the home page's code; an iPad that says it's a Mac can still go on", async () => {
  assert.equal(await get("", MAC), "/#get");
  assert.equal(await get("?go=1", MAC), env.PUBLIC_TESTFLIGHT_URL);
});

test("the browser's own platform hint beats its user agent", async () => {
  assert.equal(await get("", MAC, {}, '"Android"'), "/android");
  assert.equal(await get("", ANDROID, {}, '"Windows"'), "/#get");
  assert.equal(await get("", ANDROID, {}, '"Unknown"'), "/android");
});
