// App Store Connect API from inside a Worker: ES256 JWT signed with WebCrypto, plus the
// few TestFlight calls the beta box needs. Same claims as scripts/asc.mjs.

const ASC = "https://api.appstoreconnect.apple.com";

const b64url = (bytes) => {
  let s = "";
  for (const b of new Uint8Array(bytes)) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};
const b64urlJson = (o) => b64url(new TextEncoder().encode(JSON.stringify(o)));

export async function importP8(pem) {
  const body = pem.replace(/-----(BEGIN|END) [A-Z ]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(body), (c) => c.charCodeAt(0));
  return crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
}

export async function ascToken({ keyId, issuerId, privateKey }, now = Math.floor(Date.now() / 1000)) {
  const key = typeof privateKey === "string" ? await importP8(privateKey) : privateKey;
  const head = b64urlJson({ alg: "ES256", kid: keyId, typ: "JWT" });
  const body = b64urlJson({ iss: issuerId, iat: now, exp: now + 15 * 60, aud: "appstoreconnect-v1" });
  // WebCrypto ECDSA returns the raw r||s form JWT wants (no DER unwrapping needed).
  const sig = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(`${head}.${body}`));
  return `${head}.${body}.${b64url(sig)}`;
}

// One token per isolate, refreshed well before its 15 minutes run out.
let cached = { token: null, exp: 0, keyId: null };
export async function cachedToken(env, now = Math.floor(Date.now() / 1000)) {
  if (cached.token && cached.keyId === env.ASC_KEY_ID && cached.exp - now > 120) return cached.token;
  const token = await ascToken({ keyId: env.ASC_KEY_ID, issuerId: env.ASC_ISSUER_ID, privateKey: env.ASC_PRIVATE_KEY }, now);
  cached = { token, exp: now + 15 * 60, keyId: env.ASC_KEY_ID };
  return token;
}
export function resetTokenCache() { cached = { token: null, exp: 0, keyId: null }; }

export class AppleError extends Error {
  constructor(status, detail) { super(`App Store Connect ${status}: ${detail}`); this.status = status; }
}

export async function asc(env, method, path, body) {
  const token = await cachedToken(env);
  const res = await fetch(ASC + path, {
    method,
    headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await res.text();
  let json = null;
  try { json = text ? JSON.parse(text) : null; } catch { json = null; }
  return { status: res.status, json };
}

const q = (params) => Object.entries(params).map(([k, v]) => `${encodeURIComponent(k)}=${encodeURIComponent(v)}`).join("&");

/** Finds the external beta group by name. Returns { id, publicLink } or null. */
export async function findGroup(env, appId, name) {
  const r = await asc(env, "GET", `/v1/betaGroups?${q({ "filter[app]": appId, "filter[name]": name, "fields[betaGroups]": "name,isInternalGroup,publicLink,publicLinkEnabled", limit: 10 })}`);
  if (r.status >= 400) throw new AppleError(r.status, "betaGroups lookup failed");
  const g = (r.json?.data || []).find((x) => x.attributes?.name === name && !x.attributes?.isInternalGroup);
  return g ? { id: g.id, publicLink: g.attributes.publicLinkEnabled ? g.attributes.publicLink : null } : null;
}

async function findTester(env, email, groupId) {
  const params = { "filter[email]": email, limit: 1 };
  if (groupId) params["filter[betaGroups]"] = groupId;
  const r = await asc(env, "GET", `/v1/betaTesters?${q(params)}`);
  if (r.status >= 400) throw new AppleError(r.status, "betaTesters lookup failed");
  return r.json?.data?.[0]?.id || null;
}

/**
 * Find-or-create a tester in the group.
 * Returns "invited" (new tester, or existing tester added to the group) or "already" (already in the group).
 */
export async function inviteTester(env, email, groupId) {
  if (await findTester(env, email, groupId)) return "already";
  const created = await asc(env, "POST", "/v1/betaTesters", {
    data: {
      type: "betaTesters",
      attributes: { email },
      relationships: { betaGroups: { data: [{ type: "betaGroups", id: groupId }] } },
    },
  });
  if (created.status === 201) return "invited";
  if (created.status === 409) {
    // The tester exists on the account (another group or app). Add them to this group.
    const id = await findTester(env, email);
    if (!id) throw new AppleError(409, "tester exists but could not be found");
    const add = await asc(env, "POST", `/v1/betaGroups/${groupId}/relationships/betaTesters`, { data: [{ type: "betaTesters", id }] });
    if (add.status === 204 || add.status === 200) return "invited";
    throw new AppleError(add.status, "adding tester to group failed");
  }
  if (created.status === 422 || created.status === 400) {
    const code = created.json?.errors?.[0]?.code || "";
    if (/email/i.test(JSON.stringify(created.json?.errors || []))) return "bad_email";
    throw new AppleError(created.status, code || "tester rejected");
  }
  throw new AppleError(created.status, "creating tester failed");
}
