import { createExecutionContext, waitOnExecutionContext } from "cloudflare:test";
import { describe, expect, it, vi } from "vitest";
import { sha256Hex } from "../src/http";
import worker from "../src/index";
import { account, call, env, freshIp, soon } from "./helpers";

const WEB = "https://app.poopalz.com";
const OTHERS = [
  "https://poopalz.com", "https://www.poopalz.com", "https://poopalz.org", "http://app.poopalz.com", "https://app.poopalz.com:8443",
  "https://app.poopalz.com.evil.example", "https://evil-app.poopalz.com", "https://x.app.poopalz.com", "https://APP.poopalz.com", "null", "*",
];
const cors = (headers: Headers) => [...headers.keys()].filter((name) => name.startsWith("access-control-"));
const preflight = (path: string, origin: string) =>
  call(path, { method: "OPTIONS", headers: { origin, "access-control-request-method": "PUT", "access-control-request-headers": "authorization,content-type" } });

describe("the web app", () => {
  it("may ask first, for every method and header it uses", async () => {
    const { status, headers } = await preflight("/v1/log", WEB);
    expect(status).toBe(204);
    expect(headers.get("access-control-allow-origin")).toBe(WEB);
    expect(headers.get("access-control-allow-methods")!.split(", ").sort()).toEqual(["DELETE", "GET", "PATCH", "POST", "PUT"]);
    expect(headers.get("access-control-allow-headers")!.split(", ").sort()).toEqual(["authorization", "content-type", "x-poopalz-kinds"]);
    expect(headers.get("access-control-allow-credentials")).toBeNull();
    expect(headers.get("vary")).toBe("Origin");
  });

  it("can read answers, refusals included", async () => {
    const { token, id } = await account();
    const mine = await call("/v1/me", { token, headers: { origin: WEB } });
    expect(mine).toMatchObject({ status: 200, body: { id } });
    const refused = [
      await call("/v1/me", { headers: { origin: WEB } }),
      await call("/v1/nowhere", { headers: { origin: WEB } }),
      await call("/v1/me", { method: "POST", headers: { origin: WEB } }),
    ];
    expect(refused.map((r) => r.status)).toEqual([401, 404, 405]);
    for (const { headers } of [mine, ...refused]) {
      expect(headers.get("access-control-allow-origin")).toBe(WEB);
      expect(headers.get("access-control-expose-headers")).toBe("retry-after");
      expect(headers.get("content-type")).toContain("application/json");
      expect(headers.get("vary")).toBe("Origin");
    }
  });

  it("is the only site that may ask or read, and a phone's answers are as they were", async () => {
    for (const origin of OTHERS) {
      const asked = await preflight("/v1/me", origin);
      expect([origin, asked.status, cors(asked.headers)]).toEqual([origin, 403, []]);
      const read = await call("/health", { headers: { origin } });
      expect([origin, read.status, read.body.error?.code, cors(read.headers)]).toEqual([origin, 403, "other_site", []]);
    }
    const phone = await call("/health");
    expect([cors(phone.headers), phone.headers.get("vary")]).toEqual([[], null]);
  });

  it("gets sign-in emails that link to it, and a phone's link to poopalz.com", async () => {
    const link = async (path: string, field: string, headers: Record<string, string>) => {
      const sent: { text: string; html?: string }[] = [];
      const EMAIL = { send: async (mail: { text: string; html?: string }) => void sent.push(mail) };
      const body = { [field]: `${crypto.randomUUID()}@example.com`, challenge: await sha256Hex("secret") };
      expect((await call(path, { headers, env: { ...env, EMAIL, EMAIL_FROM: "hello@poopalz.com" } as typeof env, body })).status).toBe(202);
      const hosts = [...`${sent[0].text} ${sent[0].html ?? ""}`.matchAll(/https?:\/\/([^/\s"]+)\/signin#[\w-]+/g)].map((m) => m[1]);
      return [...new Set(hosts)];
    };
    for (const [path, field] of [["/v1/signin/code", "to"], ["/v1/signin/email", "email"]]) {
      expect(await link(path, field, { origin: WEB })).toEqual(["app.poopalz.com"]);
      expect(await link(path, field, {})).toEqual(["poopalz.com"]);
      expect(await link(path, field, { referer: `${WEB}/`, "x-forwarded-host": "app.poopalz.com" })).toEqual(["poopalz.com"]);
    }
  });

  it("reads about its browser in a sign-in email and a refused link, and a phone about the phone", async () => {
    const said = async (path: string, field: string, headers: Record<string, string>) => {
      const sent: { text: string; html?: string }[] = [];
      const EMAIL = { send: async (mail: { text: string; html?: string }) => void sent.push(mail) };
      const e = { ...env, EMAIL, EMAIL_FROM: "hello@poopalz.com" } as typeof env;
      const body = { [field]: `${crypto.randomUUID()}@example.com`, challenge: await sha256Hex("secret") };
      expect((await call(path, { headers, env: e, body })).status).toBe(202);
      const link = sent[0].text.match(/\/signin#([\w-]+)/)![1];
      const refused = await call("/v1/signin", { headers, env: e, body: { link, verifier: "asked somewhere else" } });
      expect([refused.status, refused.body.error.code]).toEqual([401, "proof_expired"]);
      return [sent[0].text, sent[0].html!, refused.body.error.message as string].map((words) => [/\bbrowser\b/.test(words), /\bphone\b/.test(words)]);
    };
    for (const [path, field] of [["/v1/signin/code", "to"], ["/v1/signin/email", "email"]]) {
      expect(await said(path, field, { origin: WEB })).toEqual(Array(3).fill([true, false]));
      expect(await said(path, field, {})).toEqual(Array(3).fill([false, true]));
    }
  });

  it("is the only site that can have a code sent, even by a POST the browser sends without asking", async () => {
    const challenge = await sha256Hex("secret");
    const sent = { emails: 0, twilio: 0, texts: 0 };
    let number = 100;
    const EMAIL = { send: async () => void sent.emails++ };
    const texts = vi.spyOn(globalThis, "fetch").mockImplementation(async (_url, init) => {
      sent.twilio++;
      if (new URLSearchParams(init!.body as string).get("Status") !== "canceled") sent.texts++;
      return Response.json({}, { status: 201 });
    });
    const e = { ...env, EMAIL, EMAIL_FROM: "hello@poopalz.com", TWILIO_KEY_SID: "SK1", TWILIO_KEY_SECRET: "s", TWILIO_VERIFY_SERVICE: "VA1" } as typeof env;
    const kept = async () => (await env.DB.prepare("SELECT (SELECT COUNT(*) FROM proofs) AS proofs, (SELECT COALESCE(SUM(count), 0) FROM rate_limits) AS counted").first())!;
    const ask = (origin?: string) => Promise.all([
      ["/v1/signin/code", { to: `${crypto.randomUUID()}@example.com`, challenge }],
      ["/v1/signin/code", { to: `+1415555${String(++number).padStart(4, "0")}`, challenge }],
      ["/v1/signin/email", { email: `${crypto.randomUUID()}@example.com`, challenge }],
    ].map(async ([path, body]) => (await call(path as string, { env: e, rawBody: JSON.stringify(body), headers: { "content-type": "text/plain", ...(origin && { origin }) } })).status));
    try {
      const before = await kept();
      for (const origin of OTHERS) expect([origin, await ask(origin)]).toEqual([origin, [403, 403, 403]]);
      expect([sent, await kept()]).toEqual([{ emails: 0, twilio: 0, texts: 0 }, before]);
      expect(await ask(WEB)).toEqual([202, 202, 202]);
      expect(sent).toMatchObject({ emails: 2, texts: 1 });
      expect(await ask()).toEqual([202, 202, 202]);
      expect(sent).toMatchObject({ emails: 4, texts: 2 });
    } finally {
      texts.mockRestore();
    }
  });

  it("is the only site that can open an invite or use up a limit, even with a picture or a socket", async () => {
    const who = await account();
    const { code } = (await call("/v1/invites", { token: who.token, method: "POST", rawBody: "{}" })).body.invite;
    const opened = () => env.DB.prepare("SELECT opened_at FROM invites WHERE code = ?1").bind(code).first<string>("opened_at");
    const counted = async () => (await env.DB.prepare("SELECT key, count FROM rate_limits ORDER BY key").all()).results;
    const before = await counted();
    const paths = [`/v1/invites/${code}?signedOut=1`, "/v1/handles/somebody", `/v1/accounts/${who.id}`];
    const pages: Record<string, string>[] = [
      { origin: "https://evil.example", upgrade: "websocket" },
      { "sec-fetch-site": "cross-site", "sec-fetch-mode": "no-cors", "sec-fetch-dest": "image" },
      { "sec-fetch-site": "same-site", "sec-fetch-mode": "no-cors", "sec-fetch-dest": "image" },
    ];
    for (const headers of pages) for (const path of paths) expect([headers, path, (await call(path, { headers })).status]).toEqual([headers, path, 403]);
    expect([await opened(), await counted()]).toEqual([null, before]);
    for (const path of paths.slice(1)) expect((await call(path, { headers: { "sec-fetch-site": "none" } })).status).toBe(200);
    expect((await call(paths[0], { headers: { origin: WEB, "sec-fetch-site": "same-site" } })).status).toBe(200);
    expect(await opened()).not.toBeNull();
  });

  it("can come in to a loo, as a phone can whatever its socket says, and can read why not", async () => {
    const who = await account();
    let play = "";
    for (const origin of [WEB, "https://api.poopalz.com", undefined]) {
      const { drop } = (await call("/v1/drops", { token: who.token, body: { type: "goodOl", to: "all", loo: "anyone" } })).body;
      play = `/v1/drops/${drop.id}/play?loo=anyone`;
      const exec = createExecutionContext();
      const headers = { upgrade: "websocket", "cf-connecting-ip": freshIp(), authorization: `Bearer ${who.token}`, ...(origin && { origin }) };
      const { status, webSocket } = await worker.fetch(new Request(`https://api.poopalz.test${play}`, { headers }), env, exec);
      expect([origin, status]).toEqual([origin, 101]);
      const heard: string[] = [];
      webSocket!.accept();
      webSocket!.addEventListener("message", ({ data }) => void heard.push(JSON.parse(String(data)).t));
      await soon(() => expect(heard).toContain("hi"));
      const inside = () => env.DB.prepare("SELECT loo FROM here WHERE account_id = ?1").bind(who.id).first();
      expect(await inside()).not.toBeNull();
      webSocket!.send(JSON.stringify({ t: "bye" }));
      await soon(async () => expect(await inside()).toBeNull());
      await waitOnExecutionContext(exec);
    }
    const refused = [
      await call(play, { headers: { origin: WEB, upgrade: "websocket" } }),
      await call(play, { token: who.token, headers: { origin: WEB } }),
      await call(`/v1/drops/${crypto.randomUUID()}/play`, { token: who.token, headers: { origin: WEB, upgrade: "websocket" } }),
    ];
    expect(refused.map(({ status, headers }) => [status, headers.get("access-control-allow-origin")])).toEqual([[401, WEB], [426, WEB], [404, WEB]]);
  });
});
