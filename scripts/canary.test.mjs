import { test } from "node:test";
import assert from "node:assert/strict";
import { generateKeyPairSync } from "node:crypto";
import { checkAsc, checkCloudflare, checkPings, checkPush, explainAsc } from "./canary.mjs";

const pem = generateKeyPairSync("ec", { namedCurve: "P-256" }).privateKey.export({ type: "pkcs8", format: "pem" });
const ascEnv = { APP_STORE_CONNECT_API_ISSUER_ID: "iss", APP_STORE_CONNECT_API_KEY_ID: "KEY123", APP_STORE_CONNECT_API_KEY_BASE64: Buffer.from(pem).toString("base64") };
const reply = (status, body) => ({ status, ok: status < 300, text: async () => JSON.stringify(body), json: async () => body });
const quiet = () => {};

test("explainAsc passes a 200, and names the agreement, a dead key and a lost role", () => {
  assert.equal(explainAsc(200, { data: [] }), null);
  assert.match(explainAsc(403, { errors: [{ code: "FORBIDDEN.REQUIRED_AGREEMENTS_MISSING_OR_EXPIRED", detail: "accept" }] }), /agreement[\s\S]*human-required/);
  assert.match(explainAsc(401, { errors: [{ code: "NOT_AUTHORIZED" }] }), /HTTP 401: NOT_AUTHORIZED[\s\S]*gh secret set/);
  assert.match(explainAsc(403, { errors: [{ code: "FORBIDDEN_ERROR" }] }), /role/);
  assert.match(explainAsc(503, null), /HTTP 503/);
});

test("checkAsc signs a token and reads apps; a bogus key ID is used when asked to break", async () => {
  const seen = [];
  const fetchImpl = async (url, opts) => {
    const kid = JSON.parse(Buffer.from(opts.headers.Authorization.split(" ")[1].split(".")[0], "base64url")).kid;
    seen.push(kid);
    return kid === "KEY123" ? reply(200, { data: [{ id: "1" }] }) : reply(401, { errors: [{ code: "NOT_AUTHORIZED" }] });
  };
  assert.equal(await checkAsc({ env: ascEnv, fetchImpl, log: quiet }), null);
  assert.match(await checkAsc({ env: { ...ascEnv, CANARY_BREAK: "asc" }, fetchImpl, log: quiet }), /HTTP 401/);
  assert.deepEqual(seen, ["KEY123", "BOGUSKEY00"]);
});

test("checkAsc names missing secrets and an unusable key without calling Apple", async () => {
  const fetchImpl = async () => assert.fail("no call");
  assert.match(await checkAsc({ env: {}, fetchImpl, log: quiet }), /Missing repo secret/);
  assert.match(await checkAsc({ env: { ...ascEnv, APP_STORE_CONNECT_API_KEY_BASE64: "bm90IGEga2V5" }, fetchImpl, log: quiet }), /not a usable \.p8/);
});

function cf(routes) {
  return async (url) => {
    const path = url.replace("https://api.cloudflare.com/client/v4", "");
    const hit = Object.entries(routes).find(([p]) => path.startsWith(p));
    return hit ? reply(...hit[1]) : reply(404, { success: false, errors: [{ code: 7003, message: "no route" }] });
  };
}
const cfEnv = { CLOUDFLARE_API_TOKEN: "t", CLOUDFLARE_ACCOUNT_ID: "acc" };
const ok = (result) => [200, { success: true, result }];
const workers = ["poopalz-api", "poopalz-com"];

test("checkCloudflare passes an active token that lists the Workers and reads D1", async () => {
  const fetchImpl = cf({ "/user/tokens/verify": ok({ status: "active" }), "/accounts/acc/workers/scripts": ok([{ id: "poopalz-api" }, { id: "poopalz-com" }]), "/accounts/acc/d1": ok([]) });
  assert.equal(await checkCloudflare({ env: cfEnv, fetchImpl, log: quiet, workers }), null);
});

test("checkCloudflare accepts an account-owned token", async () => {
  const fetchImpl = cf({ "/user/tokens/verify": [401, { success: false, errors: [{ code: 1000, message: "Invalid API Token" }] }], "/accounts/acc/tokens/verify": ok({ status: "active" }), "/accounts/acc/workers/scripts": ok([{ id: "poopalz-api" }, { id: "poopalz-com" }]), "/accounts/acc/d1": ok([]) });
  assert.equal(await checkCloudflare({ env: cfEnv, fetchImpl, log: quiet, workers }), null);
});

test("checkCloudflare fails on a dead token, a missing scope, a wrong account and a D1 refusal", async () => {
  const bad = [401, { success: false, errors: [{ code: 1000, message: "Invalid API Token" }] }];
  assert.match(await checkCloudflare({ env: cfEnv, fetchImpl: cf({ "/user/tokens/verify": bad, "/accounts/acc/tokens/verify": bad }), log: quiet, workers }), /does not accept[\s\S]*Invalid API Token/);
  assert.match(await checkCloudflare({ env: cfEnv, fetchImpl: cf({ "/user/tokens/verify": ok({ status: "disabled" }) }), log: quiet, workers }), /status disabled/);
  const active = { "/user/tokens/verify": ok({ status: "active" }) };
  assert.match(await checkCloudflare({ env: cfEnv, fetchImpl: cf({ ...active, "/accounts/acc/workers/scripts": [403, { success: false, errors: [{ code: 10000, message: "Authentication error" }] }] }), log: quiet, workers }), /can't list Workers/);
  assert.match(await checkCloudflare({ env: cfEnv, fetchImpl: cf({ ...active, "/accounts/acc/workers/scripts": ok([{ id: "poopalz-api" }]) }), log: quiet, workers }), /poopalz-com are not in this/);
  assert.match(await checkCloudflare({ env: cfEnv, fetchImpl: cf({ ...active, "/accounts/acc/workers/scripts": ok([{ id: "poopalz-api" }, { id: "poopalz-com" }]), "/accounts/acc/d1": [403, { success: false, errors: [] }] }), log: quiet, workers }), /can't read D1/);
});

test("checkCloudflare uses a bogus token when asked to break, and names missing secrets", async () => {
  const tokens = [];
  const fetchImpl = async (url, opts) => (tokens.push(opts.headers.Authorization), reply(401, { success: false, errors: [] }));
  assert.match(await checkCloudflare({ env: { ...cfEnv, CANARY_BREAK: "cloudflare" }, fetchImpl, log: quiet, workers }), /does not accept/);
  assert.ok(tokens.every((t) => t.startsWith("Bearer bogus-canary")));
  assert.match(await checkCloudflare({ env: {}, fetchImpl, log: quiet, workers }), /Missing repo secret/);
});

const pushEnv = { ...cfEnv, APNS_KEY_P8: pem, APNS_KEY_ID: "KEY123", APNS_TEAM_ID: "TEAM", PUSH_CANARY_ACCOUNT: "owner" };
const phone = (rows) => async () => reply(200, { success: true, result: [{ results: rows }] });

test("checkPush sends a silent push to the owner's phone and wants a 200", async () => {
  const sent = [];
  const send = async (token, headers, body) => { sent.push({ token, headers, body: JSON.parse(body) }); return { status: 200, reason: "" }; };
  assert.equal(await checkPush({ env: pushEnv, fetchImpl: phone([{ apns_token: "ab12" }]), send, log: quiet }), null);
  assert.equal(sent[0].token, "ab12");
  assert.equal(sent[0].headers["apns-push-type"], "background");
  assert.deepEqual(sent[0].body, { aps: { "content-available": 1 } });
});

test("checkPush fails when no phone is registered, when Apple refuses, and without its secrets", async () => {
  const none = async () => assert.fail("nothing to send to");
  assert.match(await checkPush({ env: pushEnv, fetchImpl: phone([]), send: none, log: quiet }), /no phone registered/);
  const refused = await checkPush({ env: pushEnv, fetchImpl: phone([{ apns_token: "ab12" }]), send: async () => ({ status: 400, reason: "BadDeviceToken" }), log: quiet });
  assert.match(refused, /HTTP 400: BadDeviceToken/);
  assert.doesNotMatch(refused, /ab12/);
  assert.match(await checkPush({ env: cfEnv, send: none, log: quiet }), /Missing repo secret.*APNS_KEY_P8/);
});

test("checkPings fails for a phone that couldn't register and a push Apple refused, and reads two days", async () => {
  const asked = [];
  const totals = (results) => async (_url, opts) => { asked.push(JSON.parse(opts.body)); return reply(200, { success: true, result: [{ results }] }); };
  const now = new Date("2026-12-28T07:17:00Z");
  assert.equal(await checkPings({ env: cfEnv, fetchImpl: totals([]), log: quiet, now }), null);
  assert.deepEqual(asked[0].params, ["2026-12-27"]);
  assert.doesNotMatch(asked[0].sql, /pings_off|never_asked|no_phone|no_answer/);
  assert.match(await checkPings({ env: cfEnv, fetchImpl: totals([{ name: "pings_broken", count: 2 }]), log: quiet, now }), /2 time\(s\), a phone that allows pings/);
  assert.match(await checkPings({ env: cfEnv, fetchImpl: totals([{ name: "push_refused", count: 1 }]), log: quiet, now }), /1 time\(s\), Apple or Google refused/);
  assert.match(await checkPings({ env: cfEnv, fetchImpl: async () => reply(403, { success: false, errors: [] }), log: quiet, now }), /Couldn't read the totals/);
});
