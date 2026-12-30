import { describe, expect, it } from "vitest";
import { count, dayOf } from "../src/streaks";
import { account, call, env, palUp, type TestAccount } from "./helpers";

const DAY = 86_400_000;
const ago = (days: number) => new Date(Date.now() - days * DAY).toISOString();

/** A drop from some days ago. */
async function went(who: TestAccount, days: number, extra: object = {}): Promise<string> {
  const res = await call("/v1/drops", { token: who.token, body: { type: "goodOl", to: "all", ...extra } });
  expect(res.status).toBe(201);
  if (days > 0) await env.DB.prepare("UPDATE drops SET at = ?1, day = ?2 WHERE id = ?3").bind(ago(days), ago(days).slice(0, 10), res.body.drop.id).run();
  return res.body.drop.id;
}
const react = (who: TestAccount, drop: string) => call(`/v1/drops/${drop}/reactions`, { token: who.token, body: { emoji: "🔥" } });
async function between(a: TestAccount, b: TestAccount): Promise<{ streak: number; best: number }> {
  const [ours, theirs] = await Promise.all([[a, b], [b, a]].map(async ([one, other]) => {
    const { body } = await call("/v1/pals", { token: one.token });
    const { streak, best } = body.pals.find((pal: { id: string }) => pal.id === other.id);
    return { streak, best };
  }));
  expect(ours).toEqual(theirs);
  return ours;
}
async function trio() {
  const all = await Promise.all(["Riley", "Jordan", "Sam"].map((name) => account(name)));
  for (const [i, j] of [[0, 1], [0, 2], [1, 2]]) await palUp(all[i], all[j]);
  return all;
}

describe("streaks", () => {
  it("goes up once a date for the two of them, whoever went", async () => {
    const [riley, jordan, sam] = await trio();
    const [one, two] = [await went(riley, 1), await went(jordan, 0)];
    expect(await between(riley, jordan)).toEqual({ streak: 0, best: 0 });
    await react(jordan, one);
    await react(jordan, one);
    await react(riley, two);
    await react(jordan, await went(riley, 0));
    expect(await between(riley, jordan)).toEqual({ streak: 2, best: 2 });
    // Two answers to one drop aren't an answer to each other.
    await react(sam, one);
    expect(await between(riley, sam)).toEqual({ streak: 1, best: 1 });
    expect(await between(jordan, sam)).toEqual({ streak: 0, best: 0 });
  });

  it("isn't undone by taking a reaction back, or made by a late one or your own", async () => {
    const [riley, jordan] = await trio();
    const one = await went(riley, 1);
    await react(riley, one);
    expect((await between(riley, jordan)).streak).toBe(0);
    await react(jordan, one);
    await call(`/v1/drops/${one}/reactions`, { method: "DELETE", token: jordan.token });
    await react(jordan, await went(riley, 3));
    expect((await between(riley, jordan)).streak).toBe(1);
  });

  it("loses the date only a deleted one gave, with no gap", async () => {
    const [riley, jordan] = await trio();
    const days: string[] = [];
    for (const back of [2, 1, 0]) {
      const one = await went(riley, 0);
      await react(jordan, one);
      await env.DB.prepare("UPDATE drops SET at = ?1, day = ?2 WHERE id = ?3").bind(ago(back), ago(back).slice(0, 10), one).run();
      days.push(one);
    }
    expect(await between(riley, jordan)).toEqual({ streak: 3, best: 3 });
    expect((await call(`/v1/drops/${days[1]}`, { method: "DELETE", token: riley.token })).status).toBe(200);
    expect(await between(riley, jordan)).toEqual({ streak: 2, best: 2 });
  });

  it("counts going too, from the feed, but not going by chance", async () => {
    const [riley, jordan, sam] = await trio();
    const one = await went(riley, 0);
    await went(sam, 0);
    await went(jordan, 0, { too: one });
    expect((await between(riley, jordan)).streak).toBe(1);
    expect((await between(riley, sam)).streak).toBe(0);
  });

  it("counts everybody in one loo who told each other, on the opener's date", async () => {
    const [riley, jordan, sam] = await trio();
    const tomorrow = new Date(Date.now() + DAY).toISOString().slice(0, 10);
    await went(riley, 0, { loo: "anyone" });
    const two = await went(jordan, 0, { loo: "anyone", day: tomorrow });
    await went(sam, 0, { loo: "anyone", to: [riley.id] });
    expect((await between(riley, jordan)).streak).toBe(1);
    expect((await between(riley, sam)).streak).toBe(1);
    // Sam left Jordan out, and this must not say they are here.
    expect((await between(jordan, sam)).streak).toBe(0);
    await react(riley, two);
    expect((await between(riley, jordan)).streak).toBe(1);
  });

  it("doesn't count an answer from somebody who wasn't told", async () => {
    const [riley, jordan, sam] = await trio();
    await went(sam, 0, { too: await went(riley, 0, { to: [jordan.id] }) });
    expect((await between(riley, sam)).streak).toBe(0);
  });

  it("goes by the date where they are", async () => {
    const [riley, jordan] = await trio();
    const tomorrow = new Date(Date.now() + DAY).toISOString().slice(0, 10);
    await react(jordan, await went(riley, 0));
    await react(jordan, await went(riley, 0, { day: tomorrow }));
    expect((await between(riley, jordan)).streak).toBe(2);
  });

  it("waits when nobody goes, and ends after two dates nobody answered", () => {
    const now = Date.parse("2026-06-20T12:00:00Z");
    const on = (days: Record<string, boolean>) => count(Object.entries(days).map(([day, answered]) => ({ day: `2026-06-${day}`, answered })), now);
    expect(on({ "01": true, "02": true, "10": true })).toEqual({ streak: 3, best: 3 });
    expect(on({ "01": true, "02": false, "03": true })).toEqual({ streak: 2, best: 2 });
    expect(on({ "01": true, "02": true, "03": false, "04": false })).toEqual({ streak: 0, best: 2 });
    expect(on({ "01": true, "02": false, "03": false, "04": true })).toEqual({ streak: 1, best: 1 });
    // There's still time to answer these.
    expect(on({ "01": true, "17": false, "18": false, "19": false })).toEqual({ streak: 1, best: 1 });
  });

  it("isn't ended by one added from earlier, which counts once it's answered", async () => {
    const [riley, jordan] = await trio();
    const old = await went(riley, 10);
    await env.DB.prepare("INSERT INTO answers (drop_id, account_id) VALUES (?1, ?2)").bind(old, jordan.id).run();
    const earlier = (days: number) => went(riley, 0, { earlier: true, at: ago(days), day: ago(days).slice(0, 10) });
    // Too long ago to answer, on dates after the last answered one. Two like these end a streak when somebody was told.
    for (const days of [9, 8, 7, 6, 5]) await earlier(days);
    expect(await between(riley, jordan)).toEqual({ streak: 1, best: 1 });
    await env.DB.prepare("UPDATE drops SET earlier = 0").run();
    expect(await between(riley, jordan)).toEqual({ streak: 0, best: 1 });
    await env.DB.prepare("UPDATE drops SET earlier = 1 WHERE id <> ?1").bind(old).run();
    const yesterday = await earlier(1);
    expect(await between(riley, jordan)).toEqual({ streak: 1, best: 1 });
    await react(jordan, yesterday);
    expect(await between(riley, jordan)).toEqual({ streak: 2, best: 2 });
  });

  it("isn't ended or raised by changing when one was, and its pal can still answer it", async () => {
    const [riley, jordan] = await trio();
    const move = async (drop: string, days: number) => expect((await call(`/v1/drops/${drop}`, { method: "PATCH", token: riley.token, body: { at: ago(days) } })).status).toBe(200);
    const [one, two, three] = [await went(riley, 2), await went(riley, 1), await went(riley, 0)];
    // Older apps give no date.
    await env.DB.prepare("UPDATE drops SET day = NULL WHERE id = ?1").bind(two).run();
    for (const drop of [one, two]) await env.DB.prepare("INSERT INTO answers (drop_id, account_id) VALUES (?1, ?2)").bind(drop, jordan.id).run();
    expect(await between(riley, jordan)).toEqual({ streak: 2, best: 2 });
    const dates = async () => (await env.DB.prepare("SELECT COALESCE(day, substr(at, 1, 10)) AS day FROM drops WHERE from_id = ?1 ORDER BY day").bind(riley.id).all<{ day: string }>()).results.map((row) => row.day);
    const before = await dates();
    for (const drop of [one, two, three]) await move(drop, 8);
    expect(await dates()).toEqual(before);
    await move(three, 9);
    expect(await between(riley, jordan)).toEqual({ streak: 2, best: 2 });
    await react(jordan, three);
    expect(await between(riley, jordan)).toEqual({ streak: 3, best: 3 });
  });

  it("holds a phone with the wrong clock to within a day", () => {
    const at = "2026-06-20T02:00:00.000Z";
    expect(dayOf("2026-06-19", at)).toBe("2026-06-19");
    expect(dayOf("2026-06-21", at)).toBe("2026-06-21");
    for (const wrong of ["2027-06-20", "2026-06-18", "yesterday", "2026-99-99", 7, undefined]) expect(dayOf(wrong, at)).toBe("2026-06-20");
  });
});
