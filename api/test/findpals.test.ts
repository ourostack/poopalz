import { describe, expect, it } from "vitest";
import { hashCode } from "../src/contact";
import { sha256Hex } from "../src/http";
import worker from "../src/index";
import { account, call, env, palUp, type TestAccount } from "./helpers";

/** Signs up with an email link that was already opened, or a texted code that was already typed. */
async function signedUp(name: string, kind: "email" | "phone", subject: string, extra: object = {}): Promise<TestAccount> {
  const proof = `proof-${subject}`;
  await env.DB.prepare("INSERT INTO proofs (token_hash, kind, subject, expires_at) VALUES (?1, ?2, ?3, '2999-01-01T00:00:00.000Z')").bind(await sha256Hex(proof), kind, subject).run();
  return (await call<TestAccount>("/v1/accounts", { body: { name, proof, ...extra } })).body;
}
const withEmail = (name: string, email: string) => signedUp(name, "email", email);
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

describe("an invite texted to a number", () => {
  const start = async (from: TestAccount) => (await call("/v1/invites", { token: from.token, body: {} })).body.invite.code as string;
  const gone = async (from: TestAccount, code: string, number: string, email?: string) =>
    call(`/v1/invites/${code}/sent`, { token: from.token, body: { toPhoneHash: await sha256Hex(number), ...(email && { toHash: await sha256Hex(email) }) } });
  const text = async (from: TestAccount, number: string, email?: string) => {
    const code = await start(from);
    expect((await gone(from, code, number, email)).status).toBe(200);
    return code;
  };
  /** Adds a number to an account from before sign-in. */
  const addNumber = async (who: TestAccount, number: string) => {
    await env.DB.prepare("INSERT INTO proofs (token_hash, kind, subject, expires_at, challenge) VALUES (?1, 'phone', ?2, '2999-01-01T00:00:00.000Z', ?3)").bind(await sha256Hex(number), number, await sha256Hex("v")).run();
    expect((await call("/v1/signin", { token: who.token, body: { link: number, verifier: "v" } })).body.me).toMatchObject({ id: who.id, signIns: ["phone"] });
  };

  it("is waiting when that person signs up with the number, or with the email it also went by", async () => {
    const ari = await account("Ari");
    await text(ari, "+15552010130", "sam4@example.com");
    await text(ari, "+15552010131", "kim4@example.com");
    const [sam, kim] = [await signedUp("Sam", "phone", "+15552010130"), await withEmail("Kim", "kim4@example.com")];
    for (const who of [sam, kim]) expect((await list(who)).requests).toMatchObject([{ id: ari.id }]);
    expect((await list(ari)).invites).toMatchObject([{ here: true, joinedId: null }, { here: true, joinedId: null }]);
    await call(`/v1/requests/${ari.id}/accept`, { token: sam.token, method: "POST" });
    expect((await list(ari)).invites).toContainEqual(expect.objectContaining({ joinedId: sam.id }));
  });

  it("finds nobody who wasn't invited, and nobody who blocked you", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await text(ari, "+15552010132");
    expect((await list(await signedUp("Lee", "phone", "+15552010133"))).requests).toEqual([]);
    // Sam's account is from before sign-in, so it can block Ari before the number is known to be Sam's.
    await palUp(ari, sam);
    expect((await call("/v1/blocks", { token: sam.token, body: { id: ari.id } })).status).toBeLessThan(300);
    await addNumber(sam, "+15552010132");
    expect((await list(sam)).requests).toEqual([]);
  });

  it("is waiting for an account from before sign-in that adds the number", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await text(ari, "+15552010136");
    await addNumber(sam, "+15552010136");
    expect((await list(sam)).requests).toMatchObject([{ id: ari.id }]);
  });

  it("only counts once the text has gone, and only from whoever made the invite", async () => {
    const [ari, kim] = [await account("Ari"), await account("Kim")];
    await gone(kim, await start(ari), "+15552010137");
    expect((await list(await signedUp("Sam", "phone", "+15552010137"))).requests).toEqual([]);
  });

  it("is waiting for somebody who joined before the phone could say who the text went to, once", async () => {
    const [ari, kim] = [await account("Ari"), await account("Kim")];
    const before = await signedUp("Lee", "phone", "+15552010150");
    await env.DB.prepare("UPDATE identities SET created_at = '2020-01-01T00:00:00.000Z' WHERE account_id = ?1").bind(before.id).run();
    const [code, early] = [await start(ari), await start(ari)];
    await text(kim, "+15552010151");
    const sam = await signedUp("Sam", "phone", "+15552010151");
    await call(`/v1/requests/${kim.id}`, { token: sam.token, method: "DELETE" });
    await gone(ari, code, "+15552010151");
    expect((await list(sam)).requests).toMatchObject([{ id: ari.id }]);
    await call(`/v1/requests/${ari.id}`, { token: sam.token, method: "DELETE" });
    await gone(ari, code, "+15552010151");
    expect((await list(sam)).requests).toEqual([]);
    // Somebody who was here all along isn't given away.
    await gone(ari, early, "+15552010150");
    expect((await list(before)).requests).toEqual([]);
  });

  it("can't be used to watch a lot of numbers", async () => {
    const ari = await account("Ari");
    const code = await start(ari);
    for (let i = 0; i < 50; i++) await gone(ari, code, `+1555202${1000 + i}`);
    expect((await gone(ari, code, "+15552021999")).status).toBe(429);
    // Nor emails, the older way: the invite still works, and only the matching stops.
    await invite(ari, "sam9@example.com");
    expect((await list(await withEmail("Sam", "sam9@example.com"))).requests).toEqual([]);
  });

  it("never finds a number by the field older builds use for emails", async () => {
    const ari = await account("Ari");
    await invite(ari, "+15552010138");
    expect((await list(await signedUp("Sam", "phone", "+15552010138"))).requests).toEqual([]);
  });

  it("keeps the number's hash for 90 days at most, and never as it was sent", async () => {
    const ari = await account("Ari");
    const [code, number] = [await text(ari, "+15552010134"), await sha256Hex("+15552010134")];
    const kept = () => env.DB.prepare("SELECT to_phone_hash FROM invites WHERE code = ?1").bind(code).first<string | null>("to_phone_hash");
    expect(await kept()).toMatch(/^[0-9a-f]{64}$/);
    expect(await kept()).not.toBe(number);
    await worker.scheduled({} as ScheduledController, env);
    expect(await kept()).not.toBeNull();
    await env.DB.prepare("UPDATE invites SET created_at = '2020-01-01T00:00:00.000Z' WHERE code = ?1").bind(code).run();
    await worker.scheduled({} as ScheduledController, env);
    expect(await kept()).toBeNull();
  });

  it("takes a hash only, never the number itself", async () => {
    const ari = await account("Ari");
    expect((await call(`/v1/invites/${await start(ari)}/sent`, { token: ari.token, body: { toPhoneHash: "+15552010135" } })).status).toBe(400);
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

describe("finding pals from sign-up", () => {
  const me = async (who: TestAccount) => (await call("/v1/me", { token: who.token })).body;
  const kept = (who: TestAccount) => env.DB.prepare("SELECT COUNT(*) AS n FROM findable_emails WHERE account_id = ?1").bind(who.id).first<number>("n");

  it("finds somebody who signed up with only a number, until they turn it off", async () => {
    const ari = await account("Ari");
    const sam = await signedUp("Sam", "phone", "+15552010160", { findable: true });
    expect(sam).toMatchObject({ findable: true, byPhone: true });
    expect(await me(sam)).toMatchObject({ findable: true, byPhone: true });
    expect(await find(ari, "+15552010160", "+15552010161")).toEqual([{ hash: await sha256Hex("+15552010160"), id: sam.id, name: "Sam", handle: sam.handle }]);
    await findable(sam, false);
    expect(await find(ari, "+15552010160")).toEqual([]);
    expect(await kept(sam)).toBe(0);
  });

  it("finds somebody who signed up with an email, too", async () => {
    const [ari, sam] = [await account("Ari"), await signedUp("Sam", "email", "sam6@example.com", { findable: true })];
    expect(await find(ari, "sam6@example.com")).toMatchObject([{ id: sam.id }]);
  });

  it("never finds somebody by number who blocked you", async () => {
    const [ari, sam] = [await account("Ari"), await signedUp("Sam", "phone", "+15552010162", { findable: true })];
    await palUp(ari, sam);
    await call("/v1/blocks", { token: sam.token, body: { id: ari.id } });
    expect(await find(ari, "+15552010162")).toEqual([]);
  });

  it("leaves it off for builds that don't show the switch, and for somebody who turned it off right there", async () => {
    const ari = await account("Ari");
    for (const [number, extra] of [["+15552010163", {}], ["+15552010164", { findable: false }]] as const) {
      const sam = await signedUp("Sam", "phone", number, extra);
      expect(sam).toMatchObject({ findable: false });
      expect(await me(sam)).toMatchObject({ findable: false });
      expect(await find(ari, number)).toEqual([]);
    }
  });

  it("keeps a number only for builds that say it finds you by number", async () => {
    const [ari, sam] = [await account("Ari"), await signedUp("Sam", "phone", "+15552010165")];
    await findable(sam, true);
    expect(await find(ari, "+15552010165")).toEqual([]);
    expect(await me(sam)).toMatchObject({ findable: true, byPhone: false });
    expect((await call("/v1/me", { token: sam.token, method: "PATCH", body: { findable: true, byPhone: true } })).body).toMatchObject({ findable: true, byPhone: true });
    expect(await find(ari, "+15552010165")).toMatchObject([{ id: sam.id }]);
  });

  it("still says it's on when you sign in again", async () => {
    const sam = await signedUp("Sam", "phone", "+15552010167", { findable: true });
    const [verifier, code] = ["sam-again", "123456"];
    const challenge = await sha256Hex(verifier);
    await env.DB.prepare("INSERT INTO proofs (token_hash, kind, subject, challenge, code_hash, expires_at) VALUES ('sam-again', 'phone', '+15552010167', ?1, ?2, '2999-01-01T00:00:00.000Z')")
      .bind(challenge, await hashCode(env.CONTACT_PEPPER!, code, challenge)).run();
    expect((await call("/v1/signin", { body: { code, verifier } })).body.me).toMatchObject({ id: sam.id, findable: true, byPhone: true });
  });

  it("says it's off when it couldn't be saved as you joined", async () => {
    await env.DB.prepare("CREATE TRIGGER broken BEFORE INSERT ON findable_emails BEGIN SELECT RAISE(ABORT, 'broken'); END").run();
    try {
      const sam = await signedUp("Sam", "phone", "+15552010166", { findable: true });
      expect(sam).toMatchObject({ findable: false, byPhone: false });
      expect(await me(sam)).toMatchObject({ findable: false });
    } finally {
      await env.DB.prepare("DROP TRIGGER broken").run();
    }
  });

  it("can't be used to run through every number", async () => {
    const ari = await account("Ari");
    const look = (n: number) => call("/v1/pals/find", { token: ari.token, body: { hashes: Array(n).fill("a".repeat(64)) } });
    for (let i = 0; i < 10; i++) expect((await look(50)).status).toBe(200);
    expect((await look(1)).status).toBe(429);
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
