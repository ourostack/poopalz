import { describe, expect, it } from "vitest";
import { account, call, drop, env, palUp, type TestAccount } from "./helpers";

const key = (n: number) => String(n).padStart(43, "k");
const blob = (words: string) => words.padEnd(40, "_");
const ID = "0123456789abcdef";
const show = (from: TestAccount, dropId: string, to: unknown) => call(`/v1/drops/${dropId}/details`, { method: "PUT", token: from.token, body: { to } });
const row = async (who: TestAccount) => (await call("/v1/feed", { token: who.token })).body.items[0];
const bowl = async (who: TestAccount) => (await call("/v1/bowl", { token: who.token })).body;
const register = (who: TestAccount, k: string) => call("/v1/bowl/key", { method: "PUT", token: who.token, body: { key: k } });

describe("the inner bowl", () => {
  it("passes pals each other's keys, the newest five each, and nobody else's", async () => {
    const [ari, sam, kim] = [await account("Ari"), await account("Sam"), await account("Kim")];
    await palUp(ari, sam);
    await register(kim, key(9));
    for (let n = 1; n <= 6; n++) expect((await register(sam, key(n))).status).toBe(200);
    await register(sam, key(6));
    const theirs = (await bowl(ari)).pals[sam.id];
    expect(await bowl(ari)).toEqual({ mine: [], pals: { [sam.id]: theirs } });
    expect(theirs).toEqual([2, 3, 4, 5, 6].map(key));
    expect((await bowl(sam)).mine).toEqual(theirs);
    expect((await register(sam, "short")).body.error.code).toBe("invalid_key");
  });

  it("gives each pal only what was locked for them, and says nothing to the rest", async () => {
    const [ari, sam, kim, lee] = [await account("Ari"), await account("Sam"), await account("Kim"), await account("Lee")];
    for (const pal of [sam, kim, lee]) await palUp(ari, pal);
    const d = await drop(ari, "goodOl", [sam.id, kim.id]);
    const count = async () => (await env.DB.prepare("SELECT SUM(count) AS n FROM event_counts WHERE name = 'shown_details'").first<number>("n")) ?? 0;
    const before = await count();
    // Lee wasn't told about it.
    expect((await show(ari, d.id, { [sam.id]: { [ID]: blob("sams") }, [lee.id]: { [ID]: blob("lees") } })).body).toEqual({ shown: [sam.id] });
    expect((await row(sam)).details).toEqual({ [ID]: blob("sams") });
    for (const who of [kim, ari]) expect(await row(who)).not.toHaveProperty("details");
    expect(await row(lee)).toBeUndefined();
    await show(ari, d.id, { [kim.id]: { [ID]: blob("kims") } });
    expect(await row(sam)).not.toHaveProperty("details");
    expect((await row(kim)).details).toEqual({ [ID]: blob("kims") });
    expect(await count()).toBe(before + 1);
    await show(ari, d.id, {});
    expect(await row(kim)).not.toHaveProperty("details");
  });

  it("takes only your own drop, and only blobs", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    const d = await drop(ari);
    expect((await show(sam, d.id, {})).status).toBe(404);
    for (const to of [null, [], { [sam.id]: "x" }, { [sam.id]: { nope: blob("a") } }, { [sam.id]: { [ID]: "Type 4" } }]) expect((await show(ari, d.id, to)).body.error.code).toBe("invalid_details");
  });

  it("goes when they stop being pals, and with either account", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    await register(sam, key(1));
    const d = await drop(ari);
    await show(ari, d.id, { [sam.id]: { [ID]: blob("sams") } });
    const left = () => env.DB.prepare("SELECT COUNT(*) AS n FROM drop_recipients WHERE drop_id = ?1").bind(d.id).first("n");
    await call(`/v1/pals/${sam.id}`, { method: "DELETE", token: ari.token });
    expect(await left()).toBe(0);
    await call("/v1/me", { method: "DELETE", token: sam.token });
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM bowl_keys WHERE account_id = ?1").bind(sam.id).first("n")).toBe(0);
  });
});
