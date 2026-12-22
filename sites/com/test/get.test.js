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
  const wrote = [];
  const DB = { prepare: (sql) => ({ bind: (...values) => ({ run: async () => { wrote.push([sql.split(" SET")[0], values[1]]); } }) }) };
  await get("", IPHONE, { DB });
  assert.deepEqual(wrote, []);
  await get("?invite=K7QP2XWM&go=1", IPHONE, { DB });
  assert.deepEqual(wrote, [["UPDATE invites", "k7qp2xwm"]]);
  await get("?invite=K7QP2XWM", ANDROID, { DB });
  assert.equal(wrote.length, 1, "without a Play listing, only joining the list counts");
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
  assert.equal(await get("?invite=k7qp2xwm", ANDROID, { PLAY_PACKAGE: "com.poopalz.app" }), "https://play.google.com/store/apps/details?id=com.poopalz.app&referrer=invite%3Dk7qp2xwm#get");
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
