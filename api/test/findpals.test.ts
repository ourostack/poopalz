import { describe, expect, it } from "vitest";
import { sha256Hex } from "../src/http";
import worker from "../src/index";
import { account, call, env, palUp, type TestAccount } from "./helpers";

/** Signs up with an email link that was already opened. */
async function withEmail(name: string, email: string): Promise<TestAccount> {
  const proof = `proof-${email}`;
  await env.DB.prepare("INSERT INTO proofs (token_hash, kind, subject, expires_at) VALUES (?1, 'email', ?2, '2999-01-01T00:00:00.000Z')").bind(await sha256Hex(proof), email).run();
  return (await call<TestAccount>("/v1/accounts", { body: { name, proof } })).body;
}
const list = async (who: TestAccount) => (await call("/v1/pals", { token: who.token })).body;
const find = async (who: TestAccount, ...emails: string[]) =>
  (await call("/v1/pals/find", { token: who.token, body: { hashes: await Promise.all(emails.map(sha256Hex)) } })).body.found;
const findable = (who: TestAccount, on: boolean) => call("/v1/me", { token: who.token, method: "PATCH", body: { findable: on } });
const invite = async (from: TestAccount, email: string) =>
  (await call("/v1/invites", { token: from.token, body: { toHash: await sha256Hex(email) } })).body.invite.code as string;

describe("an invite sent to an email", () => {
  it("is waiting when that person signs up, from everyone who sent one", async () => {
    const [ari, kim] = [await account("Ari"), await account("Kim")];
    const code = await invite(ari, "sam@example.com");
    await invite(ari, "sam@example.com");
    await invite(kim, "sam@example.com");
    expect((await list(kim)).invites).toMatchObject([{ here: false }]);
    const sam = await withEmail("Sam", "sam@example.com");
    // Kim sees that whoever she invited has signed up, and nothing about who they are.
    expect(await list(kim)).toMatchObject({ invites: [{ here: true, joinedId: null }], asked: [] });
    expect((await list(sam)).requests.map((r: TestAccount) => r.name).sort()).toEqual(["Ari", "Kim"]);
    // The link as well as the email is still one pal, and Ari sees who joined.
    await call("/v1/pals", { token: sam.token, body: { inviteCode: code } });
    expect((await list(sam)).requests).toMatchObject([{ name: "Kim" }]);
    await call(`/v1/requests/${kim.id}/accept`, { token: sam.token, method: "POST" });
    expect((await list(kim)).invites).toMatchObject([{ joinedId: sam.id }]);
    expect((await list(sam)).pals).toHaveLength(2);
  });

  it("finds nobody else, and nothing once it's taken back", async () => {
    const ari = await account("Ari");
    await call(`/v1/invites/${await invite(ari, "lee@example.com")}`, { token: ari.token, method: "DELETE" });
    expect((await list(await withEmail("Lee", "lee@example.com"))).requests).toEqual([]);
  });

  it("keeps the email's hash for 90 days at most, and never as it was sent", async () => {
    const ari = await account("Ari");
    const code = await invite(ari, "old@example.com");
    const kept = () => env.DB.prepare("SELECT to_hash FROM invites WHERE code = ?1").bind(code).first<string | null>("to_hash");
    expect(await kept()).toMatch(/^[0-9a-f]{64}$/);
    expect(await kept()).not.toBe(await sha256Hex("old@example.com"));
    await worker.scheduled({} as ScheduledController, env);
    expect(await kept()).not.toBeNull();
    await env.DB.prepare("UPDATE invites SET created_at = '2020-01-01T00:00:00.000Z' WHERE code = ?1").bind(code).run();
    await worker.scheduled({} as ScheduledController, env);
    expect(await kept()).toBeNull();
  });
});

describe("finding pals by email", () => {
  it("finds only people who turned it on, and stops when they turn it off", async () => {
    const [ari, sam] = [await account("Ari"), await withEmail("Sam", "sam2@example.com")];
    expect(await find(ari, "sam2@example.com")).toEqual([]);
    expect((await findable(sam, true)).body.findable).toBe(true);
    expect(await find(ari, "sam2@example.com", "nobody@example.com")).toEqual([{ hash: await sha256Hex("sam2@example.com"), id: sam.id, name: "Sam", handle: sam.handle }]);
    expect(await find(sam, "sam2@example.com")).toEqual([]);
    await findable(sam, false);
    expect(await find(ari, "sam2@example.com")).toEqual([]);
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM findable_emails WHERE account_id = ?1").bind(sam.id).first("n")).toBe(0);
  });

  it("never finds someone who blocked you", async () => {
    const [ari, sam] = [await account("Ari"), await withEmail("Sam", "sam3@example.com")];
    await findable(sam, true);
    await palUp(ari, sam);
    await call("/v1/blocks", { token: sam.token, body: { id: ari.id } });
    expect(await find(ari, "sam3@example.com")).toEqual([]);
  });

  it("takes real hashes only, 50 at a time", async () => {
    const ari = await account("Ari");
    for (const hashes of [["sam@example.com"], "x", Array(51).fill("a".repeat(64))]) {
      expect((await call("/v1/pals/find", { token: ari.token, body: { hashes } })).status).toBe(400);
    }
    expect((await call("/v1/pals/find", { token: ari.token, body: { hashes: Array(50).fill("a".repeat(64)) } })).body).toEqual({ found: [] });
  });
});

it("suggests a pal's pal who turned it on, until you hide, ask or block them", async () => {
  const [ari, sam, kim, lee] = [await account("Ari"), await account("Sam"), await account("Kim"), await account("Lee")];
  await palUp(ari, sam);
  await palUp(sam, kim);
  await palUp(sam, lee);
  expect((await list(ari)).suggestions).toEqual([]);
  await findable(kim, true);
  await findable(lee, true);
  expect((await list(ari)).suggestions).toEqual([{ id: kim.id, name: "Kim", handle: kim.handle, via: "Sam" }, { id: lee.id, name: "Lee", handle: lee.handle, via: "Sam" }]);
  await call(`/v1/suggestions/${kim.id}`, { token: ari.token, method: "DELETE" });
  await call("/v1/requests", { token: ari.token, body: { handle: lee.handle } });
  expect((await list(ari)).suggestions).toEqual([]);
});
