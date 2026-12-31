#!/usr/bin/env node
// Daily contract canaries (.github/workflows/canary.yml): checks that App Store Connect and Cloudflare still accept the
// keys TestFlight and the Worker deploys use, so a revoked key or a lapsed agreement shows up as an issue, not a failed
// release. Prints what it checked, why it failed and how to repair it; never prints a key or token.
//   node scripts/canary.mjs asc         needs APP_STORE_CONNECT_API_{ISSUER_ID,KEY_ID,KEY_BASE64}
//   node scripts/canary.mjs cloudflare  needs CLOUDFLARE_API_TOKEN, CLOUDFLARE_ACCOUNT_ID
//   node scripts/canary.mjs push        needs those two, APNS_KEY_P8, APNS_KEY_ID, APNS_TEAM_ID, PUSH_CANARY_ACCOUNT
//   node scripts/canary.mjs pings       needs CLOUDFLARE_API_TOKEN, CLOUDFLARE_ACCOUNT_ID
// CANARY_BREAK=asc|cloudflare|push swaps in a bogus key or token, to prove the canary fails and opens its issue.
import { createPrivateKey, sign } from "node:crypto";
import { readFileSync } from "node:fs";
import { connect } from "node:http2";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { ascToken } from "./asc.mjs";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..");
export const WORKER_DIRS = ["api", "sites/com", "sites/org"];

const errorsOf = (json) => (json?.errors ?? []).map((e) => [e.code, e.title, e.detail ?? e.message].filter(Boolean).join(": ")).join("; ");

/** What an App Store Connect answer means, and the repair for it. Returns null when the contract holds. */
export function explainAsc(status, json) {
  if (status >= 200 && status < 300) return null;
  const why = errorsOf(json) || `HTTP ${status}`;
  const text = JSON.stringify(json ?? {});
  if (/AGREEMENT/i.test(text)) {
    return `App Store Connect refused the key because a required agreement is missing or expired (HTTP ${status}: ${why}). ` +
      "Repair (human-required): the Account Holder signs in at https://developer.apple.com/account and accepts the pending agreement " +
      "(also under App Store Connect > Business). The key itself is fine.";
  }
  if (status === 401) {
    return `App Store Connect does not accept the API key (HTTP 401: ${why}). It was revoked, or the key ID, issuer ID or key file ` +
      "in the repo secrets don't belong together. Repair (agent-runnable with the ASC web session): App Store Connect > Users and Access > " +
      "Integrations > Team Keys: check the key is active; if not, make a new App Manager key and set APP_STORE_CONNECT_API_KEY_ID, " +
      "APP_STORE_CONNECT_API_ISSUER_ID and APP_STORE_CONNECT_API_KEY_BASE64 (base64 of the .p8) with `gh secret set`.";
  }
  if (status === 403) {
    return `App Store Connect accepted the key but refused the read (HTTP 403: ${why}). The key's role lost access to apps. ` +
      "Repair: give the key the App Manager role, or make a new one and update the three APP_STORE_CONNECT_API_* secrets.";
  }
  return `App Store Connect answered HTTP ${status}: ${why}. If it is a 5xx, Apple is having trouble and the next run should pass.`;
}

export async function checkAsc({ env = process.env, fetchImpl = fetch, log = console.log } = {}) {
  const issuerId = env.APP_STORE_CONNECT_API_ISSUER_ID;
  let keyId = env.APP_STORE_CONNECT_API_KEY_ID;
  const keyBase64 = env.APP_STORE_CONNECT_API_KEY_BASE64;
  const missing = ["APP_STORE_CONNECT_API_ISSUER_ID", "APP_STORE_CONNECT_API_KEY_ID", "APP_STORE_CONNECT_API_KEY_BASE64"].filter((k) => !env[k]);
  if (missing.length) return `Missing repo secret(s): ${missing.join(", ")}. Set them with \`gh secret set\`.`;
  if (env.CANARY_BREAK === "asc") {
    keyId = "BOGUSKEY00";
    log("CANARY_BREAK=asc: using a bogus key ID, so this run must fail.");
  }
  let token;
  try {
    token = ascToken({ keyId, issuerId, key: Buffer.from(keyBase64, "base64").toString("utf8") });
  } catch (error) {
    return `APP_STORE_CONNECT_API_KEY_BASE64 is not a usable .p8 key (${error.code ?? error.name}). Set it to the base64 of the AuthKey_<id>.p8 file.`;
  }
  const res = await fetchImpl("https://api.appstoreconnect.apple.com/v1/apps?limit=1&fields[apps]=bundleId", { headers: { Authorization: `Bearer ${token}` } });
  const text = await res.text();
  let json = null;
  try { json = text ? JSON.parse(text) : null; } catch { json = { errors: [{ detail: text.slice(0, 200) }] }; }
  const failure = explainAsc(res.status, json);
  if (!failure) log(`App Store Connect: the API key reads apps (HTTP ${res.status}, ${json?.data?.length ?? 0} app on the first page).`);
  return failure;
}

const workerName = (dir) => readFileSync(join(ROOT, dir, "wrangler.toml"), "utf8").match(/^name\s*=\s*"([^"]+)"/m)?.[1];

export async function checkCloudflare({ env = process.env, fetchImpl = fetch, log = console.log, workers = WORKER_DIRS.map(workerName) } = {}) {
  let token = env.CLOUDFLARE_API_TOKEN;
  const account = env.CLOUDFLARE_ACCOUNT_ID;
  const missing = ["CLOUDFLARE_API_TOKEN", "CLOUDFLARE_ACCOUNT_ID"].filter((k) => !env[k]);
  if (missing.length) return `Missing repo secret(s): ${missing.join(", ")}. Set them with \`gh secret set\`.`;
  if (env.CANARY_BREAK === "cloudflare") {
    token = "bogus-canary-token-0000000000000000000000";
    log("CANARY_BREAK=cloudflare: using a bogus token, so this run must fail.");
  }
  const get = async (path) => {
    const res = await fetchImpl(`https://api.cloudflare.com/client/v4${path}`, { headers: { Authorization: `Bearer ${token}` } });
    let json = null;
    try { json = await res.json(); } catch { json = null; }
    return { status: res.status, json, ok: res.ok && json?.success !== false };
  };
  const repair = "Repair (agent-runnable with the Cloudflare dashboard session): My Profile (or Manage Account) > API Tokens: roll or recreate the " +
    "deploy token with Workers Scripts: Edit, D1: Edit and Workers Routes/Custom Domains for poopalz.com and poopalz.org, then " +
    "`gh secret set CLOUDFLARE_API_TOKEN`.";

  // A user token verifies at /user/tokens/verify, an account-owned token at /accounts/<id>/tokens/verify.
  // When both refuse, report the user endpoint's answer: the account one only adds "could not route" for a bad account ID.
  let verify = await get("/user/tokens/verify");
  if (!verify.ok) {
    const asAccount = await get(`/accounts/${account}/tokens/verify`);
    if (asAccount.ok) verify = asAccount;
  }
  const state = verify.json?.result?.status;
  if (!verify.ok || state !== "active") {
    return `Cloudflare does not accept CLOUDFLARE_API_TOKEN (HTTP ${verify.status}, status ${state ?? "none"}: ${errorsOf(verify.json) || "no detail"}). ${repair}`;
  }
  const expires = verify.json.result.expires_on;
  log(`Cloudflare: the token is active${expires ? `, expires ${expires}` : ", no expiry"}.`);

  const scripts = await get(`/accounts/${account}/workers/scripts`);
  if (!scripts.ok) {
    return `The token can't list Workers for CLOUDFLARE_ACCOUNT_ID (HTTP ${scripts.status}: ${errorsOf(scripts.json) || "no detail"}), so \`wrangler deploy\` will fail. ` +
      `Check the account ID, and that the token has Workers Scripts: Edit on that account. ${repair}`;
  }
  const names = new Set((scripts.json.result ?? []).map((s) => s.id));
  const absent = workers.filter((w) => w && !names.has(w));
  if (absent.length) {
    return `Worker(s) ${absent.join(", ")} are not in this Cloudflare account, so CLOUDFLARE_ACCOUNT_ID may point at the wrong account, or they were deleted (the next deploy recreates them).`;
  }
  log(`Cloudflare: Workers ${workers.join(", ")} are in the account.`);

  const d1 = await get(`/accounts/${account}/d1/database?per_page=1`);
  if (!d1.ok) {
    return `The token can't read D1 (HTTP ${d1.status}: ${errorsOf(d1.json) || "no detail"}), so the api deploy's migrations will fail. ${repair}`;
  }
  log("Cloudflare: the token reads D1, which the api deploy's migrations need.");
  return null;
}

/** The rows a question gets from the live database, or why it couldn't be asked. */
async function readDatabase(env, fetchImpl, sql, params) {
  const database = readFileSync(join(ROOT, "api/wrangler.toml"), "utf8").match(/^database_id\s*=\s*"([^"]+)"/m)[1];
  const res = await fetchImpl(`https://api.cloudflare.com/client/v4/accounts/${env.CLOUDFLARE_ACCOUNT_ID}/d1/database/${database}/query`, {
    method: "POST",
    headers: { Authorization: `Bearer ${env.CLOUDFLARE_API_TOKEN}`, "Content-Type": "application/json" },
    body: JSON.stringify({ sql, params }),
  });
  const json = await res.json();
  if (!res.ok || !json.success) return { failure: `HTTP ${res.status}: ${errorsOf(json) || "no detail"}` };
  return { rows: json.result[0].results };
}

const APNS_TOPIC = "com.poopalz.app";

/** One request to Apple's production push server, which speaks only HTTP/2. */
function apnsSend(token, headers, body) {
  return new Promise((resolve, reject) => {
    const session = connect("https://api.push.apple.com");
    session.on("error", reject);
    const request = session.request({ ":method": "POST", ":path": `/3/device/${token}`, ...headers });
    let status = 0;
    let text = "";
    request.setTimeout(20_000, () => { session.destroy(); reject(new Error("Apple did not answer within 20 seconds")); });
    request.on("response", (h) => { status = h[":status"]; });
    request.on("data", (chunk) => { text += chunk; });
    request.on("error", reject);
    request.on("end", () => { session.close(); resolve({ status, reason: text ? JSON.parse(text).reason : "" }); });
    request.end(body);
  });
}

/**
 * A real push to the owner's TestFlight or App Store phone, using the token the app registered. It's silent, so nobody is
 * bothered, but Apple checks the key, topic, token and environment as for any other: a 200 means pushes go out.
 */
export async function checkPush({ env = process.env, fetchImpl = fetch, send = apnsSend, log = console.log } = {}) {
  const needs = ["CLOUDFLARE_API_TOKEN", "CLOUDFLARE_ACCOUNT_ID", "APNS_KEY_P8", "APNS_KEY_ID", "APNS_TEAM_ID", "PUSH_CANARY_ACCOUNT"];
  const missing = needs.filter((k) => !env[k]);
  if (missing.length) return `Missing repo secret(s): ${missing.join(", ")}. Set them with \`gh secret set\` (api/README.md, Push).`;
  const { rows, failure } = await readDatabase(env, fetchImpl, "SELECT apns_token FROM devices WHERE account_id = ?1 AND environment = 'production' ORDER BY updated_at DESC LIMIT 1", [env.PUSH_CANARY_ACCOUNT]);
  if (failure) return `Couldn't read the phone's token from D1 (${failure}).`;
  const token = rows[0]?.apns_token;
  if (!token) {
    return "The owner's account has no phone registered for pushes, so nothing can reach it. Either notifications are off on that phone, it's signed out, " +
      "Apple said the token was dead, or the app stopped registering. Open the app on the phone; if this still fails, the app or POST /v1/devices is broken.";
  }
  let jwt;
  try {
    const b64 = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
    const input = `${b64({ alg: "ES256", kid: env.CANARY_BREAK === "push" ? "BOGUSKEY00" : env.APNS_KEY_ID })}.${b64({ iss: env.APNS_TEAM_ID, iat: Math.floor(Date.now() / 1000) })}`;
    jwt = `${input}.${sign("sha256", Buffer.from(input), { key: createPrivateKey(env.APNS_KEY_P8), dsaEncoding: "ieee-p1363" }).toString("base64url")}`;
  } catch (error) {
    return `APNS_KEY_P8 is not a usable .p8 key (${error.code ?? error.name}).`;
  }
  const { status, reason } = await send(token, { authorization: `bearer ${jwt}`, "apns-topic": APNS_TOPIC, "apns-push-type": "background", "apns-priority": "5" },
    JSON.stringify({ aps: { "content-available": 1 } }));
  if (status !== 200) return `Apple refused a push to the owner's phone (HTTP ${status}: ${reason || "no reason"}). BadDeviceToken means the token isn't a production one; InvalidProviderToken means the key, key ID or team is wrong.`;
  log("Push: Apple took a silent push to the owner's phone (HTTP 200).");
  return null;
}

/**
 * Whether anybody's phone went without pings through a fault of ours, today or yesterday. It reads only the day's totals,
 * which don't say who. People who have pings off, or were never asked, are fine as they are.
 */
export async function checkPings({ env = process.env, fetchImpl = fetch, log = console.log, now = new Date() } = {}) {
  const missing = ["CLOUDFLARE_API_TOKEN", "CLOUDFLARE_ACCOUNT_ID"].filter((k) => !env[k]);
  if (missing.length) return `Missing repo secret(s): ${missing.join(", ")}. Set them with \`gh secret set\`.`;
  const since = new Date(now.getTime() - 86_400_000).toISOString().slice(0, 10);
  const { rows, failure } = await readDatabase(env, fetchImpl, "SELECT name, SUM(count) AS count FROM event_counts WHERE day >= ?1 AND name IN ('pings_broken', 'push_refused') GROUP BY name", [since]);
  if (failure) return `Couldn't read the totals from D1 (${failure}).`;
  const counts = Object.fromEntries(rows.map((row) => [row.name, row.count]));
  const wrong = [
    counts.pings_broken && `${counts.pings_broken} time(s), a phone that allows pings couldn't register for them. Either iOS gave it no token (check the app's push entitlement and profile) or POST /v1/devices refused it (check the Worker's logs).`,
    counts.push_refused && `${counts.push_refused} time(s), a push service refused a push it should have taken. The Worker's logs give the reason: search them for "apns:", "fcm:" and "web push:".`,
  ].filter(Boolean);
  if (wrong.length) return `Since ${since}: ${wrong.join(" ")} \`node scripts/how-its-going.mjs --days 2\` shows the totals.`;
  log(`Pings: since ${since}, every phone that allows them could register, and Apple and Google refused none.`);
  return null;
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const which = process.argv[2];
  const checks = { asc: checkAsc, cloudflare: checkCloudflare, push: checkPush, pings: checkPings };
  if (!checks[which]) { console.error("usage: canary.mjs asc|cloudflare|push|pings"); process.exit(2); }
  const failure = await checks[which]();
  if (failure) { console.error(failure); process.exit(1); }
}
