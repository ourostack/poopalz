#!/usr/bin/env node
// App Store Connect API calls that apple-distribution-kit does not make yet (POST, PATCH, DELETE).
//   node scripts/asc.mjs GET /v1/apps?filter[bundleId]=com.poopalz.app
//   node scripts/asc.mjs POST /v1/bundleIds '{"data":{...}}'
// Auth: the kit's config ($APPLE_DISTRIBUTION_KIT_CONFIG, else ~/Library/Application Support/AppleDistributionKit/
// app-store-connect/config.json): { keyId, issuerId, privateKeyPath }. Prints the JSON answer; never prints the key.
import { createPrivateKey, sign } from "node:crypto";
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

export function ascConfig() {
  const path = process.env.APPLE_DISTRIBUTION_KIT_CONFIG
    || join(homedir(), "Library/Application Support/AppleDistributionKit/app-store-connect/config.json");
  const c = JSON.parse(readFileSync(path, "utf8"));
  return { keyId: c.keyId, issuerId: c.issuerId, key: readFileSync(c.privateKeyPath, "utf8") };
}

export function ascToken({ keyId, issuerId, key }, now = Math.floor(Date.now() / 1000)) {
  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
  const head = b64({ alg: "ES256", kid: keyId, typ: "JWT" });
  const body = b64({ iss: issuerId, iat: now, exp: now + 15 * 60, aud: "appstoreconnect-v1" });
  const sig = sign("sha256", Buffer.from(`${head}.${body}`), { key: createPrivateKey(key), dsaEncoding: "ieee-p1363" });
  return `${head}.${body}.${sig.toString("base64url")}`;
}

export async function asc(method, path, body, config = ascConfig()) {
  const res = await fetch(`https://api.appstoreconnect.apple.com${path}`, {
    method,
    headers: { Authorization: `Bearer ${ascToken(config)}`, "Content-Type": "application/json" },
    body: body === undefined ? undefined : typeof body === "string" ? body : JSON.stringify(body),
  });
  const text = await res.text();
  return { status: res.status, json: text ? JSON.parse(text) : null };
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const [method, path, body] = process.argv.slice(2);
  if (!method || !path) { console.error("usage: asc.mjs METHOD /v1/path [json-body]"); process.exit(2); }
  const r = await asc(method.toUpperCase(), path, body);
  console.log(JSON.stringify({ status: r.status, ...r.json }, null, 2));
  process.exit(r.status < 400 ? 0 : 1);
}
