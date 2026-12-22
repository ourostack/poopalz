import { beforeAll, describe, expect, it, vi } from "vitest";
import {
  createEmailLink, emailLinkMessage, exchangeAppleCode, newSecret, normalizeEmail, PROVIDERS, revokeAppleToken, verifyIdentity, type AppleSignInKey,
} from "../src/account";
import { sha256Hex } from "../src/http";

const now = new Date("2026-12-22T12:00:00Z");
const seconds = now.getTime() / 1000;
const url64 = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const json64 = (value: object) => url64(new TextEncoder().encode(JSON.stringify(value)));
const rsa = { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]) };

let apple: CryptoKeyPair;
let stranger: CryptoKeyPair;
let keys: object[];

beforeAll(async () => {
  apple = (await crypto.subtle.generateKey(rsa, true, ["sign", "verify"])) as CryptoKeyPair;
  stranger = (await crypto.subtle.generateKey(rsa, true, ["sign", "verify"])) as CryptoKeyPair;
  keys = [{ ...((await crypto.subtle.exportKey("jwk", apple.publicKey)) as JsonWebKey), kid: "k1" }];
});

async function token(claims: object = {}, { signer = apple, header = {} }: { signer?: CryptoKeyPair; header?: object } = {}): Promise<string> {
  const body = {
    iss: "https://appleid.apple.com", aud: "com.example.app", sub: "001.abc", exp: seconds + 600, iat: seconds,
    nonce: await sha256Hex("raw"), email: "sam@example.com", email_verified: "true", ...claims,
  };
  const unsigned = `${json64({ alg: "RS256", kid: "k1", ...header })}.${json64(body)}`;
  return `${unsigned}.${url64(new Uint8Array(await crypto.subtle.sign(rsa.name, signer.privateKey, new TextEncoder().encode(unsigned))))}`;
}

const keyServer = (status = 200) => vi.fn<typeof fetch>(async () => Response.json({ keys }, { status }));
const verify = (identityToken: string, rawNonce = "raw", fetcher: typeof fetch = keyServer(), provider = PROVIDERS.apple) =>
  verifyIdentity(provider, { identityToken, rawNonce }, { clientIds: ["com.example.app"], fetcher, now });

describe("verifyIdentity", () => {
  it("gives who Apple vouches for", async () => {
    expect(await verify(await token())).toEqual({ sub: "001.abc", email: "sam@example.com" });
    expect(await verify(await token({ aud: ["other", "com.example.app"], is_private_email: true }))).toEqual({ sub: "001.abc", email: null });
  });

  it("gives who Google vouches for, with an address only when Google runs it", async () => {
    const google = async (claims: object) => verify(await token({ iss: "https://accounts.google.com", ...claims }), "raw", keyServer(), PROVIDERS.google);
    expect(await google({ email: "Sam@gmail.com" })).toEqual({ sub: "001.abc", email: "sam@gmail.com" });
    expect(await google({ iss: "accounts.google.com", hd: "example.com" })).toMatchObject({ email: "sam@example.com" });
    expect(await google({})).toMatchObject({ email: null });
    await expect(google({ iss: "https://appleid.apple.com" })).rejects.toMatchObject({ code: "invalid_issuer", message: expect.stringContaining("Google") });
  });

  it("drops an email Apple didn't verify", async () => {
    expect((await verify(await token({ email_verified: false }))).email).toBeNull();
    expect((await verify(await token({ email: undefined }))).email).toBeNull();
  });

  it("refuses a token for another issuer, app, sign-in or time", async () => {
    const refused: [object, string][] = [
      [{ iss: "https://evil.example" }, "invalid_issuer"],
      [{ aud: "com.other.app" }, "invalid_audience"],
      [{ aud: undefined }, "invalid_audience"],
      [{ exp: seconds }, "expired_identity_token"],
      [{ exp: undefined }, "expired_identity_token"],
      [{ iat: seconds + 301 }, "invalid_identity_token"],
      [{ nonce: "raw" }, "invalid_nonce"],
      [{ nonce: undefined }, "invalid_nonce"],
      [{ sub: "" }, "invalid_identity_token"],
    ];
    for (const [claims, code] of refused) await expect(verify(await token(claims)), JSON.stringify(claims)).rejects.toMatchObject({ code });
    await expect(verify(await token(), "")).rejects.toMatchObject({ code: "invalid_nonce", status: 400 });
  });

  it("refuses a token Apple didn't sign", async () => {
    const good = await token();
    const [head, , signature] = good.split(".");
    const forged = [
      await token({}, { signer: stranger }),
      `${head}.${json64({ sub: "someone-else" })}.${signature}`,
      `${good.slice(0, good.lastIndexOf("."))}.`,
      `${good.slice(0, good.lastIndexOf("."))}.***`,
      await token({}, { header: { alg: "none" } }),
      await token({}, { header: { alg: "HS256" } }),
      await token({}, { header: { kid: "unknown" } }),
      "", "a.b", "a.b.c", `${good}.x`,
    ];
    for (const bad of forged) await expect(verify(bad), bad.slice(0, 40)).rejects.toMatchObject({ code: "invalid_identity_token" });
  });

  it("says when Apple can't be reached, rather than blaming the token", async () => {
    await expect(verify(await token(), "raw", keyServer(500))).rejects.toMatchObject({ code: "provider_unavailable", status: 502 });
    const down = vi.fn<typeof fetch>(async () => { throw new TypeError("offline"); });
    await expect(verify(await token(), "raw", down)).rejects.toMatchObject({ code: "provider_unavailable" });
  });
});

describe("revoking Sign in with Apple", () => {
  it("signs its requests with your key and trades a code for the token it revokes", async () => {
    const pair = (await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"])) as CryptoKeyPair;
    const pkcs8 = new Uint8Array((await crypto.subtle.exportKey("pkcs8", pair.privateKey)) as ArrayBuffer);
    const key: AppleSignInKey = {
      teamId: "TEAM", keyId: "KEY", clientId: "com.example.app",
      privateKey: `-----BEGIN PRIVATE KEY-----\n${btoa(String.fromCharCode(...pkcs8))}\n-----END PRIVATE KEY-----`,
    };
    const calls: [string, URLSearchParams][] = [];
    const fetcher = vi.fn<typeof fetch>(async (input, init) => {
      calls.push([String(input), new URLSearchParams(String(init?.body))]);
      return Response.json({ refresh_token: "r1" });
    });
    expect(await exchangeAppleCode("code-1", key, fetcher)).toBe("r1");
    expect(await revokeAppleToken("r1", key, fetcher)).toBe(true);
    expect(calls.map(([to]) => to)).toEqual(["https://appleid.apple.com/auth/token", "https://appleid.apple.com/auth/revoke"]);
    expect(calls[0]?.[1].get("code")).toBe("code-1");
    expect(calls[1]?.[1].get("token")).toBe("r1");

    const [head = "", body = "", signature = ""] = (calls[0]?.[1].get("client_secret") ?? "").split(".");
    const bytes = (part: string) => Uint8Array.from(atob(part.replace(/-/g, "+").replace(/_/g, "/")), (char) => char.charCodeAt(0));
    expect(JSON.parse(atob(body.replace(/-/g, "+").replace(/_/g, "/")))).toMatchObject({ iss: "TEAM", sub: "com.example.app", aud: "https://appleid.apple.com" });
    const checked = await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, pair.publicKey, bytes(signature), new TextEncoder().encode(`${head}.${body}`));
    expect(checked).toBe(true);

    const refused = vi.fn<typeof fetch>(async () => new Response("{}", { status: 400 }));
    expect(await exchangeAppleCode("old", key, refused)).toBeNull();
    expect(await revokeAppleToken("old", key, refused)).toBe(false);
  });
});

describe("emailed links", () => {
  it("puts a new secret after the # and stores only its hash", async () => {
    const link = await createEmailLink("poopalz.com", { now });
    const secret = new URL(link.url).hash.slice(1);
    expect(link.url).toBe(`https://poopalz.com/signin#${secret}`);
    expect(secret).toMatch(/^[A-Za-z0-9_-]{43}$/);
    expect(link.tokenHash).toBe(await sha256Hex(secret));
    expect(link.expiresAt.toISOString()).toBe("2026-12-22T12:15:00.000Z");
    expect(newSecret()).not.toBe(newSecret());
  });

  it("matches one address however it's typed, and refuses what can't be one", () => {
    expect(normalizeEmail("  Sam@Example.CO.UK ")).toBe("sam@example.co.uk");
    for (const bad of [null, 7, "", "sam", "sam@example", "a b@example.com", "a@b@example.com", "<x>@example.com", `${"a".repeat(250)}@example.com`]) {
      expect(normalizeEmail(bad), String(bad)).toBeNull();
    }
  });

  it("says the same in text and HTML, with the app's name escaped", () => {
    const mail = emailLinkMessage("Salt & Co", { url: "https://a.example/signin#t" });
    expect(mail.text).toContain("https://a.example/signin#t");
    expect(mail.html).toContain('href="https://a.example/signin#t"');
    expect(mail.html).toContain("Salt &amp; Co");
    expect(mail.text).toContain("15 minutes");
  });
});
