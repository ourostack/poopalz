import { vi } from "vitest";
import { createExecutionContext, waitOnExecutionContext } from "cloudflare:test";
import { env as baseEnv } from "cloudflare:workers";
import { sha256Hex } from "../src/http";
import worker, { type Env } from "../src/index";
import { pauses } from "../src/push";

export const env = baseEnv as unknown as Env;

pauses.ms = pauses.ms.map(() => 0);

export interface CallOptions {
  method?: string;
  token?: string;
  body?: unknown;
  ip?: string;
  env?: Env;
  rawBody?: string | Uint8Array;
  headers?: Record<string, string>;
  /** The app can read a kind it doesn't know. */
  anyKind?: boolean;
}

export interface CallResult<T = any> {
  status: number;
  body: T;
  headers: Headers;
}

let ipCounter = 0;
export function freshIp(): string {
  ipCounter++;
  return `10.${Math.floor(Math.random() * 250)}.${Math.floor(ipCounter / 250)}.${ipCounter % 250}`;
}

/** Calls the worker and waits for its waitUntil work (push) to finish. */
export async function call<T = any>(path: string, opts: CallOptions = {}): Promise<CallResult<T>> {
  const headers: Record<string, string> = { "cf-connecting-ip": opts.ip ?? freshIp(), ...opts.headers };
  if (opts.token) headers.authorization = `Bearer ${opts.token}`;
  if (opts.anyKind) headers["x-poopalz-kinds"] = "any";
  let body: string | Uint8Array | undefined = opts.rawBody;
  if (body) headers["content-length"] = String(body.length);
  if (opts.body !== undefined) {
    headers["content-type"] = "application/json";
    body = JSON.stringify(opts.body);
  }
  const request = new Request(`https://api.poopalz.test${path}`, {
    method: opts.method ?? (body !== undefined ? "POST" : "GET"),
    headers,
    body,
  });
  const ctx = createExecutionContext();
  const res = await worker.fetch(request, opts.env ?? env, ctx);
  await waitOnExecutionContext(ctx);
  if (res.headers.get("content-type") === "image/png") return { status: res.status, body: new Uint8Array(await res.arrayBuffer()) as T, headers: res.headers };
  const text = await res.text();
  return { status: res.status, body: text ? JSON.parse(text) : undefined, headers: res.headers };
}

export interface TestAccount {
  id: string;
  token: string;
  name: string;
  handle: string;
  inviteCode: string;
}

/** What signing in gives someone new: an email link they opened, or a texted code they typed. */
export async function newProof(kind: "email" | "phone" = "email", subject = `${crypto.randomUUID()}@example.com`): Promise<string> {
  const proof = crypto.randomUUID();
  await env.DB.prepare("INSERT INTO proofs (token_hash, kind, subject, expires_at) VALUES (?1, ?2, ?3, '2999-01-01T00:00:00.000Z')").bind(await sha256Hex(proof), kind, subject).run();
  return proof;
}

export async function account(name = "Ari"): Promise<TestAccount> {
  const res = await call<TestAccount>("/v1/accounts", { body: { name, proof: await newProof() } });
  if (res.status !== 201) throw new Error(`account create failed: ${res.status} ${JSON.stringify(res.body)}`);
  return res.body;
}

/** An account with no way in but its token. Builds from before sign-in made these, and the ones left are kept. */
export async function beforeSignIn(name = "Ari"): Promise<TestAccount> {
  const made = await account(name);
  await env.DB.prepare("DELETE FROM identities WHERE account_id = ?1").bind(made.id).run();
  return made;
}

export async function palUp(a: TestAccount, b: TestAccount): Promise<void> {
  const res = await call("/v1/pals", { token: a.token, body: { inviteCode: b.inviteCode } });
  if (res.status !== 201) throw new Error(`pal failed: ${res.status} ${JSON.stringify(res.body)}`);
}

export async function drop(from: TestAccount, type = "goodOl", to: string[] | "all" = "all", e?: Env) {
  const res = await call("/v1/drops", { token: from.token, body: { type, to, line: 0 }, env: e });
  if (res.status !== 201) throw new Error(`drop failed: ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.drop as { id: string; type: string; at: string; ourLine: string };
}

/** A real P-256 key in PKCS#8 PEM, shaped like an Apple .p8. */
export async function makeP8(): Promise<{ pem: string; publicKey: CryptoKey }> {
  const pair = (await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"])) as CryptoKeyPair;
  const der = new Uint8Array((await crypto.subtle.exportKey("pkcs8", pair.privateKey)) as ArrayBuffer);
  let bin = "";
  for (const b of der) bin += String.fromCharCode(b);
  const b64 = btoa(bin).replace(/(.{64})/g, "$1\n");
  return { pem: `-----BEGIN PRIVATE KEY-----\n${b64}\n-----END PRIVATE KEY-----\n`, publicKey: pair.publicKey };
}

/** Waits until this holds. It ends as soon as it does; the ten seconds are for GitHub's machines, where one took over a second. */
export const soon = <T>(holds: () => T | Promise<T>) => vi.waitFor(holds, { timeout: 10_000 });
