import { test, beforeEach } from "node:test";
import assert from "node:assert/strict";
import { generateKeyPairSync, verify } from "node:crypto";
import { ascToken, resetTokenCache } from "../src/asc.js";
import { handleBeta, handleConfig } from "../src/beta.js";
import { validEmail } from "get-the-app";
import worker from "../src/index.js";

const { privateKey, publicKey } = generateKeyPairSync("ec", { namedCurve: "P-256" });
const pem = privateKey.export({ type: "pkcs8", format: "pem" });
const env = (extra = {}) => ({ ASC_KEY_ID: "KEY123", ASC_ISSUER_ID: "issuer-uuid", ASC_PRIVATE_KEY: pem, ...extra });

// A fake App Store Connect: routes keyed by "METHOD path-prefix"; records every call.
const parse = (b) => { if (!b || typeof b !== "string") return b; try { return JSON.parse(b); } catch { return b; } };
function mockApple(routes) {
  const calls = [];
  globalThis.fetch = async (input, init = {}) => {
    const url = new URL(typeof input === "string" ? input : input.url);
    const method = init.method || "GET";
    const call = { method, path: url.pathname, search: url.searchParams, body: parse(init.body), auth: init.headers?.Authorization };
    calls.push(call);
    for (const [key, fn] of routes) {
      const [m, p] = key.split(" ");
      if (m === method && url.pathname === p) {
        const out = typeof fn === "function" ? fn(call) : fn;
        if (out instanceof Error) throw out;
        return new Response(out.body === undefined ? null : JSON.stringify(out.body), { status: out.status });
      }
    }
    return new Response("{}", { status: 500 });
  };
  return calls;
}

const group = { status: 200, body: { data: [{ id: "grp1", attributes: { name: "Poopalz Pals", isInternalGroup: false, publicLinkEnabled: true, publicLink: "https://testflight.apple.com/join/abc" } }] } };
const noTester = { status: 200, body: { data: [] } };
const post = (body, headers = {}) => new Request("https://poopalz.com/api/beta", { method: "POST", headers: { "content-type": "application/json", "cf-connecting-ip": "1.2.3.4", ...headers }, body: JSON.stringify(body) });

beforeEach(() => resetTokenCache());

test("JWT is ES256 with the App Store Connect claims and a valid signature", async () => {
  const now = 1_800_000_000;
  const token = await ascToken({ keyId: "KEY123", issuerId: "issuer-uuid", privateKey: pem }, now);
  const [h, b, s] = token.split(".");
  assert.deepEqual(JSON.parse(Buffer.from(h, "base64url")), { alg: "ES256", kid: "KEY123", typ: "JWT" });
  assert.deepEqual(JSON.parse(Buffer.from(b, "base64url")), { iss: "issuer-uuid", iat: now, exp: now + 900, aud: "appstoreconnect-v1" });
  const sig = Buffer.from(s, "base64url");
  assert.equal(sig.length, 64, "raw r||s signature");
  assert.ok(verify("sha256", Buffer.from(`${h}.${b}`), { key: publicKey, dsaEncoding: "ieee-p1363" }, sig));
});

test("new email: creates the tester in the group", async () => {
  const calls = mockApple([["GET /v1/betaGroups", group], ["GET /v1/betaTesters", noTester], ["POST /v1/betaTesters", { status: 201, body: { data: { id: "t1" } } }]]);
  const res = await handleBeta(post({ email: " Pal@Example.com " }), env());
  assert.equal(res.status, 200);
  assert.equal((await res.json()).status, "invited");
  const g = calls[0];
  assert.equal(g.search.get("filter[app]"), "6849847138");
  assert.equal(g.search.get("filter[name]"), "Poopalz Pals");
  assert.match(g.auth, /^Bearer ey/);
  const create = calls.find((c) => c.method === "POST");
  assert.equal(create.body.data.attributes.email, "pal@example.com");
  assert.deepEqual(create.body.data.relationships.betaGroups.data, [{ type: "betaGroups", id: "grp1" }]);
});

test("tester already in the group: says so and creates nothing", async () => {
  const calls = mockApple([["GET /v1/betaGroups", group], ["GET /v1/betaTesters", { status: 200, body: { data: [{ id: "t9" }] } }]]);
  const res = await handleBeta(post({ email: "pal@example.com" }), env());
  assert.equal((await res.json()).status, "already");
  assert.equal(calls.filter((c) => c.method === "POST").length, 0);
});

test("tester exists elsewhere (409): adds them to the group", async () => {
  let lookups = 0;
  const calls = mockApple([
    ["GET /v1/betaGroups", group],
    ["GET /v1/betaTesters", () => (lookups++ === 0 ? noTester : { status: 200, body: { data: [{ id: "t7" }] } })],
    ["POST /v1/betaTesters", { status: 409, body: { errors: [{ code: "ENTITY_ERROR.ATTRIBUTE.INVALID.DUPLICATE" }] } }],
    ["POST /v1/betaGroups/grp1/relationships/betaTesters", { status: 204 }],
  ]);
  const res = await handleBeta(post({ email: "pal@example.com" }), env());
  assert.equal((await res.json()).status, "invited");
  const add = calls.at(-1);
  assert.deepEqual(add.body, { data: [{ type: "betaTesters", id: "t7" }] });
  assert.equal(calls[1].search.get("filter[betaGroups]"), "grp1");
  assert.equal(calls[3].search.get("filter[betaGroups]"), null);
});

test("group missing: beta opens soon", async () => {
  mockApple([["GET /v1/betaGroups", { status: 200, body: { data: [] } }]]);
  const res = await handleBeta(post({ email: "pal@example.com" }), env());
  assert.equal(res.status, 503);
  assert.equal((await res.json()).status, "not_open");
});

test("an internal group with the same name doesn't count", async () => {
  mockApple([["GET /v1/betaGroups", { status: 200, body: { data: [{ id: "i1", attributes: { name: "Poopalz Pals", isInternalGroup: true } }] } }]]);
  assert.equal((await (await handleBeta(post({ email: "pal@example.com" }), env())).json()).status, "not_open");
});

test("Apple errors and network failures: apple_down", async () => {
  mockApple([["GET /v1/betaGroups", { status: 500, body: {} }]]);
  assert.equal((await (await handleBeta(post({ email: "pal@example.com" }), env())).json()).status, "apple_down");
  mockApple([["GET /v1/betaGroups", new TypeError("network")]]);
  const res = await handleBeta(post({ email: "pal@example.com" }), env());
  assert.equal(res.status, 502);
  assert.equal((await res.json()).status, "apple_down");
});

test("bad emails are rejected before Apple is called", async () => {
  const calls = mockApple([]);
  for (const email of ["", "nope", "a@b", "a b@c.com", "x".repeat(250) + "@a.com", 42]) {
    const res = await handleBeta(post({ email }), env());
    assert.equal(res.status, 400);
    assert.equal((await res.json()).status, "bad_email");
  }
  assert.equal(calls.length, 0);
  assert.ok(validEmail("first.last+tag@sub.example.co.uk"));
});

test("honeypot filled: looks like success, calls nobody", async () => {
  const calls = mockApple([]);
  const res = await handleBeta(post({ email: "bot@example.com", website: "http://spam" }), env());
  assert.equal((await res.json()).status, "invited");
  assert.equal(calls.length, 0);
});

test("rate limited per IP", async () => {
  const calls = mockApple([]);
  const keys = [];
  const BETA_LIMITER = { limit: async ({ key }) => (keys.push(key), { success: false }) };
  const res = await handleBeta(post({ email: "pal@example.com" }), env({ BETA_LIMITER }));
  assert.equal(res.status, 429);
  assert.equal((await res.json()).status, "rate_limited");
  assert.deepEqual(keys, ["1.2.3.4"]);
  assert.equal(calls.length, 0);
});

test("Turnstile, when configured, must pass", async () => {
  mockApple([["POST /turnstile/v0/siteverify", { status: 200, body: { success: false } }]]);
  const res = await handleBeta(post({ email: "pal@example.com", "cf-turnstile-response": "tok" }), env({ TURNSTILE_SECRET: "s" }));
  assert.equal(res.status, 403);
  assert.equal((await res.json()).status, "bot");
});

test("missing secrets: beta opens soon, not a crash", async () => {
  const res = await handleBeta(post({ email: "pal@example.com" }), {});
  assert.equal((await res.json()).status, "not_open");
});

test("GET is not allowed; config is empty without Turnstile", async () => {
  assert.equal((await handleBeta(new Request("https://poopalz.com/api/beta"), env())).status, 405);
  assert.deepEqual(await handleConfig({}).json(), { turnstileSiteKey: null });
});

test("worker serves the app-site-association file at both paths, as JSON, without redirecting", async () => {
  for (const host of ["poopalz.com", "www.poopalz.com"]) {
    for (const p of ["/.well-known/apple-app-site-association", "/apple-app-site-association"]) {
      const res = await worker.fetch(new Request(`https://${host}${p}`), {});
      assert.equal(res.status, 200);
      assert.equal(res.headers.get("content-type"), "application/json");
      const body = await res.json();
      assert.deepEqual(body.applinks.details[0].appIDs, ["743GT2AJ24.com.poopalz.app"]);
      assert.deepEqual(body.applinks.details[0].components, [{ "/": "/p/*" }, { "/": "/signin" }]);
      assert.deepEqual(body.webcredentials.apps, ["743GT2AJ24.com.poopalz.app"]);
    }
  }
});

test("worker serves assetlinks.json as JSON, without redirecting, for the app Android is sent to", async () => {
  const res = await worker.fetch(new Request("https://poopalz.com/.well-known/assetlinks.json"), {});
  assert.equal(res.status, 200);
  assert.equal(res.headers.get("content-type"), "application/json");
  const [{ relation, target }] = await res.json();
  assert.deepEqual(relation, ["delegate_permission/common.handle_all_urls"]);
  assert.equal(target.namespace, "android_app");
  assert.equal(target.package_name, "com.poopalz.app");
  assert.ok(target.sha256_cert_fingerprints.length > 0);
  for (const print of target.sha256_cert_fingerprints) assert.match(print, /^([0-9A-F]{2}:){31}[0-9A-F]{2}$/);
});
