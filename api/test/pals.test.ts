import { describe, expect, it } from "vitest";
import { account, call, env, palUp, type TestAccount } from "./helpers";

const mine = async (who: TestAccount) => (await call("/v1/pals", { token: who.token })).body;
const invite = async (from: TestAccount) => (await call("/v1/invites", { token: from.token, body: {} })).body.invite.code as string;
const ask = (from: TestAccount, handle: string) => call("/v1/requests", { token: from.token, body: { handle } });

describe("an invite made for one person", () => {
  it("says who it's from, makes you pals, and shows the inviter who joined", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    const code = await invite(ari);
    expect((await call(`/v1/invites/${code.toUpperCase()}`)).body).toEqual({ from: { name: "Ari", handle: ari.handle } });
    expect((await mine(ari)).invites).toMatchObject([{ code, openedAt: null, joinedId: null }]);
    expect((await call("/v1/pals", { token: sam.token, body: { inviteCode: code } })).body).toMatchObject({ created: true, pal: { id: ari.id } });
    // The same invite again, or the inviter's own link, changes nothing.
    for (const inviteCode of [code, ari.inviteCode]) {
      expect((await call("/v1/pals", { token: sam.token, body: { inviteCode } })).body.created).toBe(false);
    }
    expect(await mine(ari)).toMatchObject({ pals: [{ id: sam.id }], invites: [{ code, joinedId: sam.id }] });
  });

  it("says when it's your own, also after a new link, and still answers a sign-in that has ended", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    const { inviteCode } = (await call("/v1/me/invite-code", { token: ari.token, method: "POST" })).body;
    const from = { name: "Ari", handle: ari.handle };
    for (const code of [inviteCode, await invite(ari)]) {
      expect((await call(`/v1/invites/${code}`, { token: ari.token })).body).toEqual({ from, yours: true });
      expect((await call(`/v1/invites/${code}`, { token: sam.token })).body).toEqual({ from });
      expect(await call(`/v1/invites/${code}`, { token: "ended" })).toMatchObject({ status: 200, body: { from } });
    }
  });

  it("stops working when it's cancelled, and only its maker can cancel it", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    const code = await invite(ari);
    await call(`/v1/invites/${code}`, { token: sam.token, method: "DELETE" });
    expect((await call(`/v1/invites/${code}`)).status).toBe(200);
    await call(`/v1/invites/${code}`, { token: ari.token, method: "DELETE" });
    expect((await call(`/v1/invites/${code}`)).status).toBe(404);
  });
});

it("a new link replaces the old one", async () => {
  const ari = await account("Ari");
  const { inviteCode } = (await call("/v1/me/invite-code", { token: ari.token, method: "POST" })).body;
  expect(inviteCode).not.toBe(ari.inviteCode);
  expect((await call(`/v1/invites/${ari.inviteCode}`)).status).toBe(404);
  expect((await call(`/v1/invites/${inviteCode}`)).status).toBe(200);
});

describe("asking by handle", () => {
  it("shows who you're still waiting on, until they say yes", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await ask(sam, ari.handle);
    expect((await mine(sam)).asked).toMatchObject([{ id: ari.id, name: "Ari" }]);
    await call(`/v1/requests/${sam.id}/accept`, { token: ari.token, method: "POST" });
    expect(await mine(sam)).toMatchObject({ asked: [], pals: [{ id: ari.id }] });
  });

  it("makes you pals once they say yes", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    expect(await ask(sam, `@${ari.handle.toUpperCase()}`)).toMatchObject({ status: 202, body: { asked: { name: "Ari" } } });
    expect(await mine(ari)).toMatchObject({ pals: [], requests: [{ id: sam.id, name: "Sam", handle: sam.handle }] });
    expect((await call(`/v1/requests/${sam.id}/accept`, { token: ari.token, method: "POST" })).body).toMatchObject({ created: true, pal: { id: sam.id } });
    expect(await mine(ari)).toMatchObject({ pals: [{ id: sam.id }], requests: [] });
  });

  it("asking each other makes you pals at once, and an invite settles an open ask", async () => {
    const [ari, sam, kim] = [await account("Ari"), await account("Sam"), await account("Kim")];
    await ask(sam, ari.handle);
    expect((await ask(ari, sam.handle)).status).toBe(201);
    await ask(kim, ari.handle);
    await palUp(kim, ari);
    expect((await mine(ari)).requests).toEqual([]);
  });

  it("a no stays quiet, and so does a block", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    const first = await ask(sam, ari.handle);
    await call(`/v1/requests/${sam.id}`, { token: ari.token, method: "DELETE" });
    expect(await ask(sam, ari.handle)).toMatchObject({ status: first.status, body: first.body });
    expect((await mine(ari)).requests).toEqual([]);

    const pest = await account("Pest");
    await ask(pest, ari.handle);
    expect((await call("/v1/blocks", { token: ari.token, body: { id: pest.id } })).status).toBe(201);
    expect((await ask(pest, ari.handle)).status).toBe(202);
    expect((await mine(ari)).requests).toEqual([]);
    // Neither of them can tell from their own list, and asking back doesn't undo a block.
    for (const turnedDown of [sam, pest]) expect((await mine(turnedDown)).asked).toMatchObject([{ id: ari.id, handle: ari.handle }]);
    expect((await ask(ari, pest.handle)).status).toBe(202);
    expect((await mine(ari)).pals).toEqual([]);
  });

  it("needs a real handle that isn't yours", async () => {
    const ari = await account("Ari");
    expect((await ask(ari, "nobody_here")).body.error.code).toBe("pal_not_found");
    expect((await ask(ari, ari.handle)).body.error.code).toBe("cannot_pal_self");
    expect((await call("/v1/requests/someone/accept", { token: ari.token, method: "POST" })).status).toBe(404);
  });
});

it("deleting your account takes your invites and asks with it", async () => {
  const [ari, sam] = [await account("Ari"), await account("Sam")];
  await invite(ari);
  await ask(ari, sam.handle);
  await call("/v1/me", { token: ari.token, method: "DELETE" });
  expect((await mine(sam)).requests).toEqual([]);
  expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM invites WHERE account_id = ?1").bind(ari.id).first("n")).toBe(0);
});
