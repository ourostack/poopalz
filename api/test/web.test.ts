import { describe, expect, it } from "vitest";
import { sha256Hex } from "../src/http";
import { account, call, env } from "./helpers";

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

  it("is the only site that may: no other can ask or read, and a phone's answers are as they were", async () => {
    for (const origin of OTHERS) {
      const asked = await preflight("/v1/me", origin);
      expect([origin, asked.status, cors(asked.headers)]).toEqual([origin, 405, []]);
      const read = await call("/health", { headers: { origin } });
      expect([origin, read.status, cors(read.headers)]).toEqual([origin, 200, []]);
    }
    const phone = await call("/health");
    expect([cors(phone.headers), phone.headers.get("vary")]).toEqual([[], null]);
  });

  it("gets sign-in emails that link to it, and anybody else's link to poopalz.com", async () => {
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
      for (const origin of OTHERS) expect(await link(path, field, { origin, referer: `${WEB}/`, "x-forwarded-host": "app.poopalz.com" })).toEqual(["poopalz.com"]);
    }
  });
});
