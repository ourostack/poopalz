import { describe, expect, it } from "vitest";
import { BLOB_MAX } from "../src/gutlog";
import { account as anonymous, call, env, type TestAccount } from "./helpers";
import vectors from "./log-vectors.json";

const { seal } = vectors;
const bytes = (text: string) => Uint8Array.from(atob(text.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0));
const put = (a: TestAccount, body: object = {}) =>
  call("/v1/log", { method: "PUT", token: a.token, body: { baseVersion: 0, keyId: seal.keyId, blob: seal.blob, ...body } });
async function account(): Promise<TestAccount> {
  const a = await anonymous();
  await env.DB.prepare("INSERT INTO identities (kind, subject, account_id, created_at) VALUES ('email', ?1, ?1, '')").bind(a.id).run();
  return a;
}
const remove = (a: TestAccount, version: number) => call(`/v1/log?version=${version}`, { method: "DELETE", token: a.token });
const get = async (token: string) => (await call("/v1/log", { token })).body.log;

describe("the backed-up gut log", () => {
  it("comes back as it was saved, to its owner only", async () => {
    const [a, b] = [await account(), await account()];
    expect(await get(a.token)).toBeNull();
    const { version } = (await put(a)).body;
    expect(await get(a.token)).toEqual({ version, keyId: seal.keyId, blob: seal.blob, updatedAt: expect.any(String) });
    expect(await get(b.token)).toBeNull();
    expect((await call("/v1/log")).status).toBe(401);
  });

  it("a phone that missed a save, or holds another key, can't replace it", async () => {
    const a = await account();
    const first = (await put(a)).body.version;
    const second = (await put(a, { baseVersion: first })).body.version;
    for (const stale of [{}, { baseVersion: first }, { baseVersion: second, keyId: "0".repeat(16) }]) {
      expect((await put(a, { ...stale, blob: "x".repeat(60) })).body.error.code).toBe("log_conflict");
    }
    expect(await get(a.token)).toMatchObject({ version: second, blob: seal.blob });
  });

  it("starting over takes a new key and never reuses a version", async () => {
    const a = await account();
    const { version } = (await put(a)).body;
    expect((await remove(a, version)).status).toBe(200);
    expect(await get(a.token)).toBeNull();
    expect((await put(a, { baseVersion: version })).status).toBe(409);
    expect((await put(a, { keyId: "0".repeat(16) })).body.version).toBeGreaterThan(version);
  });

  it("a late delete leaves a newer backup alone", async () => {
    const a = await account();
    const first = (await put(a)).body.version;
    await put(a, { baseVersion: first });
    expect((await remove(a, first)).body.error.code).toBe("log_conflict");
    expect(await get(a.token)).toMatchObject({ version: first + 1 });
  });

  it("an account from before sign-in can't start one, because merging it would lose the log", async () => {
    expect((await put(await anonymous())).body.error.code).toBe("sign_in_first");
  });

  it("goes with the account", async () => {
    const a = await account();
    await put(a);
    await call("/v1/me", { method: "DELETE", token: a.token });
    expect(await env.DB.prepare("SELECT 1 FROM gut_logs WHERE account_id = ?1").bind(a.id).first()).toBeNull();
  });

  it("holds the largest blob, and refuses a bigger one or anything that isn't one", async () => {
    const a = await account();
    expect((await put(a, { blob: "x".repeat(BLOB_MAX) })).status).toBe(200);
    const refused: [object, number, string][] = [
      [{ blob: "x".repeat(BLOB_MAX + 1) }, 413, "log_too_big"],
      [{ blob: '{"entries":[]}' }, 400, "invalid_blob"],
      [{ keyId: "key" }, 400, "invalid_key_id"],
      [{ baseVersion: -1 }, 400, "invalid_base_version"],
      [{ bristol: 4 }, 400, "unexpected_field"],
    ];
    for (const [body, status, code] of refused) expect(await put(a, body), code).toMatchObject({ status, body: { error: { code } } });
  });

  it("the shared example opens with its key and account, and no other", async () => {
    const [blob, key] = [bytes(seal.blob), bytes(seal.key)];
    const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", key));
    expect([...digest.slice(0, 8)].map((b) => b.toString(16).padStart(2, "0")).join("")).toBe(seal.keyId);
    expect(blob[0]).toBe(1);
    const aes = await crypto.subtle.importKey("raw", key, "AES-GCM", false, ["decrypt"]);
    const open = async (id: string) => {
      const additionalData = new TextEncoder().encode(`poopalz.log.v1:${id}`);
      const packed = await crypto.subtle.decrypt({ name: "AES-GCM", iv: blob.slice(1, 13), additionalData }, aes, blob.slice(13));
      return new Response(new Blob([packed]).stream().pipeThrough(new DecompressionStream("deflate-raw"))).text();
    };
    expect(await open(seal.accountId)).toBe(seal.plaintext);
    await expect(open("someone-else")).rejects.toThrow();
  });
});
