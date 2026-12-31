// Between the phone and the release's own API (scripts/walk-api.mjs, unchanged). The phone talks to :8792. A test asks :8793
// to hold or lose the answer to the next POST /v1/drops, to cut the signal, and what a pal sees. The pal is a real account
// on the same API, without a phone.   usage: node wire.mjs <the release's folder>
import { spawnSync } from "node:child_process";
import { createHash, randomBytes } from "node:crypto";
import { readdirSync, statSync } from "node:fs";
import http from "node:http";
import net from "node:net";
import { tmpdir } from "node:os";
import path from "node:path";
const [HELPER, API, WIRE, ASK] = [8790, 8791, 8792, 8793], app = process.argv[2];
let armed = false, held = null, cut = false, sends = 0;
const ends = new Set(), pals = new Map();
const say = (...words) => console.log(new Date().toISOString().slice(11, 19), ...words);

const wire = http.createServer((ask, answer) => {
  const isSend = ask.method === "POST" && ask.url === "/v1/drops", hold = isSend && armed;
  if (hold) armed = false;
  const headers = { ...ask.headers };
  if (hold) delete headers["accept-encoding"];
  const up = http.request({ host: "127.0.0.1", port: API, method: ask.method, path: ask.url, headers }, (got) => {
    if (isSend) sends += 1;
    if (/^\/v1\/(drops|session|signin|accounts|me)/.test(ask.url)) say(`wire: ${ask.method} ${ask.url.split("?")[0]} ${got.statusCode}${hold ? " HELD" : ""}`);
    const head = { ...got.headers };
    if (!hold) { answer.writeHead(got.statusCode, head); return got.pipe(answer); }
    delete head["content-length"]; delete head["transfer-encoding"];
    const parts = [];
    got.on("data", (part) => parts.push(part)).on("end", () => {
      answer.writeHead(got.statusCode, head); answer.write(" ");
      const drip = setInterval(() => answer.write(" "), 2000);
      answer.on("close", () => { clearInterval(drip); say("wire: the phone let go of the held answer"); });
      held = (lose) => { clearInterval(drip); say(lose ? "wire: LOST the held answer" : "wire: let the held answer go"); lose ? answer.destroy() : answer.end(Buffer.concat(parts)); };
    });
  });
  up.on("error", () => answer.destroy());
  ask.pipe(up);
});
wire.on("upgrade", (ask, phone, first) => {
  const api = net.connect(API, "127.0.0.1", () => {
    const lines = [`${ask.method} ${ask.url} HTTP/1.1`];
    for (let i = 0; i < ask.rawHeaders.length; i += 2) lines.push(`${ask.rawHeaders[i]}: ${ask.rawHeaders[i + 1]}`);
    api.write(lines.join("\r\n") + "\r\n\r\n"); if (first.length) api.write(first);
    phone.pipe(api); api.pipe(phone);
  });
  for (const [end, other] of [[phone, api], [api, phone]]) { end.on("error", () => {}); end.on("close", () => other.destroy()); }
});
wire.on("connection", (end) => { if (cut) return end.destroy(); ends.add(end); end.on("close", () => ends.delete(end)); });
wire.listen(WIRE, "127.0.0.1");

function db(sql) {
  const state = readdirSync(tmpdir()).filter((one) => one.startsWith("poopalz-walk-")).map((one) => path.join(tmpdir(), one)).sort((a, b) => statSync(b).mtimeMs - statSync(a).mtimeMs)[0];
  const made = spawnSync("npx", ["wrangler", "d1", "execute", "poopalz", "--local", "--persist-to", path.join(state, "db"), "--json", "--command", sql], { cwd: path.join(app, "api"), encoding: "utf8", env: { ...process.env, CI: "1" } });
  if (made.status !== 0) throw new Error(`${made.stdout}${made.stderr}`);
  return JSON.parse(made.stdout)[0].results;
}
async function api(method, where, { token, body } = {}) {
  const got = await fetch(`http://127.0.0.1:${API}${where}`, { method, headers: { ...(token && { authorization: `Bearer ${token}` }), ...(body && { "content-type": "application/json" }) }, body: body && JSON.stringify(body) });
  const text = await got.text();
  return { status: got.status, body: text ? JSON.parse(text) : null };
}
async function must(...all) { const got = await api(...all); if (got.status >= 300) throw new Error(`${all[0]} ${all[1]}: ${got.status} ${JSON.stringify(got.body)}`); return got.body; }

const answers = {
  async ready() { await fetch(`http://127.0.0.1:${API}/`); return "yes"; },
  hold() { armed = true; held = null; return "armed"; },
  holding() { return held ? "yes" : null; },
  release() { const go = held; held = null; if (!go) return null; go(false); return "gone"; },
  lose() { const go = held; held = null; if (!go) return null; go(true); return "lost"; },
  cut() { cut = true; for (const end of ends) end.destroy(); return "cut"; },
  mend() { cut = false; return "mended"; },
  sends() { return String(sends); },
  /** Signs a pal up and makes them pals with whoever has `of` for a name. */
  async pal(q) {
    const name = q.get("name"), to = `${name.toLowerCase()}@example.com`, verifier = randomBytes(32).toString("hex");
    await must("POST", "/v1/signin/code", { body: { to, challenge: createHash("sha256").update(verifier).digest("hex") } });
    let code = null;
    for (let i = 0; i < 40 && !code; i++) { const got = await fetch(`http://127.0.0.1:${HELPER}/code?to=${to}`); if (got.ok) code = await got.text(); else await new Promise((r) => setTimeout(r, 500)); }
    const { proof } = await must("POST", "/v1/signin", { body: { code, verifier } });
    const made = await must("POST", "/v1/accounts", { body: { name, proof } });
    pals.set(name, made.token);
    const [{ invite_code: inviteCode }] = db(`SELECT invite_code FROM accounts WHERE name = '${q.get("of")}'`);
    await must("POST", "/v1/pals", { token: made.token, body: { inviteCode } });
    return "pals";
  },
  /** What the pal's feed has from somebody, newest first: `<kind> <when> <id>` on each line, or "nothing". */
  async feed(q) {
    const { items } = await must("GET", "/v1/feed", { token: pals.get(q.get("name")) });
    return items.filter((one) => !one.mine).map((one) => `${one.type} ${one.at} ${one.id.slice(0, 8)}`).join("\n") || "nothing";
  },
  made() { return String(db("SELECT COUNT(*) AS n FROM drops")[0].n); },
  /** The board's news for somebody, posted to the API as the idea board does. */
  async news(q) {
    let to = "f".repeat(64);
    try { to = db(`SELECT ideas_news FROM accounts WHERE name = '${q.get("name")}'`)[0].ideas_news ?? to; } catch (error) { say(`news: ${String(error.message).match(/no such column[^"\n]*/)?.[0] ?? error.message.slice(0, 200)}`); }
    const got = await api("POST", "/v1/ideas/news", { body: { to, kind: q.get("kind"), ...(q.get("update") && { update: true }) } });
    return `${got.status} ${JSON.stringify(got.body)}`;
  },
};
http.createServer(async (request, response) => {
  const url = new URL(request.url, "http://ask"), what = url.pathname.slice(1);
  try {
    const answer = await answers[what]?.(url.searchParams);
    if (!["ready", "holding"].includes(what)) say(`ask: ${what} ${url.search} -> ${String(answer).replace(/\n/g, " | ")}`);
    response.writeHead(answer == null ? 404 : 200); response.end(answer ?? "");
  } catch (error) { if (what !== "ready") say(`ask: ${what} failed: ${error.message}`); response.writeHead(what === "ready" ? 503 : 500); response.end(String(error.message)); }
}).listen(ASK, "127.0.0.1");
