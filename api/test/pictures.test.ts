import { describe, expect, it } from "vitest";
import { PICTURE_MAX } from "../src/pictures";
import worker from "../src/index";
import { account, call, drop, env, palUp, type TestAccount } from "./helpers";

/** The head of a PNG `size` across, then `length` bytes in all. The API reads no more of it than that. */
function png(size = 192, length = 100): Uint8Array {
  const bytes = new Uint8Array(length);
  bytes.set([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52]);
  new DataView(bytes.buffer).setUint32(16, size);
  new DataView(bytes.buffer).setUint32(20, size);
  return bytes;
}
const send = (from: TestAccount, dropId: string, rawBody = png()) => call(`/v1/drops/${dropId}/pictures`, { token: from.token, rawBody });
const see = async (who: TestAccount, id: string) => (await call(`/v1/pictures/${id}`, { token: who.token })).status;
const react = (who: TestAccount, dropId: string, body: object) => call(`/v1/drops/${dropId}/reactions`, { token: who.token, body });

describe("pictures", () => {
  it("shows one to the pals who were told, and to nobody else", async () => {
    const [ari, sam, cal, eve] = [await account("Ari"), await account("Sam"), await account("Cal"), await account("Eve")];
    for (const pal of [sam, cal, eve]) await palUp(ari, pal);
    await palUp(sam, eve);
    const d = await drop(ari, "giant", [sam.id, cal.id]);
    const { status, body: { id } } = await send(sam, d.id);
    expect(status).toBe(201);
    expect((await call(`/v1/pictures/${id}`, { token: ari.token })).body).toEqual(png());
    expect(await see(sam, id)).toBe(200);
    // Cal was told but isn't Sam's pal. Eve is Sam's pal but wasn't told.
    expect(await see(cal, id)).toBe(404);
    expect(await see(eve, id)).toBe(404);
    expect((await call(`/v1/pictures/${id}`)).status).toBe(401);
    expect((await send(eve, d.id)).status).toBe(404);
    await call(`/v1/pals/${sam.id}`, { method: "DELETE", token: ari.token });
    expect(await see(ari, id)).toBe(404);
  });

  it("rides on a reaction, and goes a day after the reaction does", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    const d = await drop(ari);
    const first = (await send(sam, d.id)).body.id;
    // A retry is the same picture, so it stays.
    for (let i = 0; i < 2; i++) expect((await react(sam, d.id, { picture: first })).body.reaction).toMatchObject({ emoji: "👀", picture: first });
    expect((await call("/v1/feed", { token: ari.token })).body.items[0].reactions).toMatchObject([{ emoji: "👀", picture: first }]);
    const second = (await send(sam, d.id)).body.id;
    await react(sam, d.id, { picture: second });
    await react(sam, d.id, { emoji: "🔥" });
    expect((await call("/v1/feed", { token: ari.token })).body.items[0].reactions[0]).not.toHaveProperty("picture");
    const third = (await send(sam, d.id)).body.id;
    await react(sam, d.id, { picture: third });
    await env.DB.prepare("UPDATE pictures SET at = ?2 WHERE id = ?1").bind(first, "2026-01-01T00:00:00.000Z").run();
    await env.DB.prepare("UPDATE pictures SET at = ?2 WHERE id = ?1").bind(third, "2026-01-01T00:00:00.000Z").run();
    const sweep = () => worker.scheduled({} as ScheduledController, env);
    await sweep();
    expect([await see(ari, first), await see(ari, second), await see(ari, third)]).toEqual([404, 200, 200]);
    await call(`/v1/drops/${d.id}/reactions`, { method: "DELETE", token: sam.token });
    await sweep();
    expect(await see(ari, third)).toBe(404);
  });

  it("only takes a small PNG, and only lets you react with your own", async () => {
    const [ari, sam, cal] = [await account("Ari"), await account("Sam"), await account("Cal")];
    await palUp(ari, sam);
    await palUp(ari, cal);
    const d = await drop(ari);
    for (const bad of [new Uint8Array(100), png(192, 30), png(257), png(0)]) expect((await send(sam, d.id, bad)).body.error.code).toBe("invalid_picture");
    expect((await send(sam, d.id, png(192, PICTURE_MAX + 1))).status).toBe(413);
    const { id } = (await send(sam, d.id)).body;
    for (const picture of [id, "nope", 7]) expect((await react(cal, d.id, { picture })).body.error.code).toBe("invalid_picture");
  });

  it("sends what was reported with the report, and lets a muzzled account send no more", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    const d = await drop(ari);
    const { id } = (await send(sam, d.id, png(10))).body;
    for (let i = 0; i < 5; i++) await send(sam, d.id);
    const sent: { text: string; attachments: { content: Uint8Array }[] }[] = [];
    const EMAIL = { send: async (mail: (typeof sent)[number]) => void sent.push(mail) };
    await call("/v1/blocks", { token: ari.token, env: { ...env, EMAIL, EMAIL_FROM: "hello@poopalz.com" } as never, body: { id: sam.id, report: true, picture: id } });
    expect(sent[0].text).toContain("the reported one first");
    expect(sent[0].attachments).toHaveLength(5);
    expect(sent[0].attachments[0].content).toEqual(png(10));
    const cal = await account("Cal");
    await palUp(cal, sam);
    await call("/v1/blocks", { token: cal.token, env: { ...env, EMAIL, EMAIL_FROM: "hello@poopalz.com" } as never, body: { id: sam.id, report: true, picture: id } });
    expect(sent[1].text).toContain("The reported picture had already gone.");
    await env.DB.prepare("UPDATE accounts SET muzzled = 1 WHERE id = ?1").bind(sam.id).run();
    expect((await send(sam, (await drop(sam)).id)).body.error.code).toBe("muzzled");
  });

  it("becomes what your own poo looks like when you drew it, and only yours", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    const d = await drop(ari);
    const draw = async (who: TestAccount) => (await call(`/v1/drops/${d.id}/pictures?drawn=1`, { token: who.token, rawBody: png() })).body.id;
    const shown = async () => (await call("/v1/feed", { token: sam.token })).body.items[0].picture;
    const theirs = await draw(sam);
    expect(await shown()).toBeUndefined();
    const first = await draw(ari);
    expect([await shown(), await see(sam, first)]).toEqual([first, 200]);
    const second = await draw(ari);
    await env.DB.prepare("UPDATE pictures SET at = '2026-01-01T00:00:00.000Z' WHERE id <> ?1").bind(theirs).run();
    await worker.scheduled({} as ScheduledController, env);
    expect([await shown(), await see(sam, first), await see(sam, second), await see(ari, theirs)]).toEqual([second, 404, 200, 200]);
  });

  it("goes with either account", async () => {
    const [ari, sam] = [await account("Ari"), await account("Sam")];
    await palUp(ari, sam);
    const d = await drop(ari);
    await send(sam, d.id);
    await send(ari, d.id);
    await call("/v1/me", { method: "DELETE", token: ari.token });
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM pictures WHERE drop_id = ?1").bind(d.id).first("n")).toBe(0);
  });
});
