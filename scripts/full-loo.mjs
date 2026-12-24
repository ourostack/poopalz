// How the live screen holds up as more people come in: fake phones against the real Worker on this computer.
//
//   node scripts/full-loo.mjs [--people 1,2,3,8,30] [--seconds 8] [--each tap|pour]
//
// Everybody chucks at once, the worst a loo can get. `tap` is 3 a second each, `pour` is 9, a finger held down.
// It says how long one takes to reach the others, how many never do, and how much each phone has to take in.
// The database is new and thrown away, and nothing here touches production.
import { spawn, spawnSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { setTimeout as sleep } from "node:timers/promises";
import { fileURLToPath } from "node:url";

const option = (name, or) => { const at = process.argv.indexOf(`--${name}`); return at < 0 ? or : process.argv[at + 1]; };
const crowds = option("people", "1,2,3,8,30").split(",").map(Number);
const seconds = Number(option("seconds", 8));
const rate = { tap: 3, pour: 9 }[option("each", "tap")];
const PORT = Number(process.env.OURO_BACKEND_PORT_2 ?? 8797);
const base = `http://127.0.0.1:${PORT}`;
const MOST = 60;

const api = path.join(path.dirname(fileURLToPath(import.meta.url)), "..", "api");
const state = mkdtempSync(path.join(tmpdir(), "poopalz-loo-"));
const env = { ...process.env, CLOUDFLARE_API_TOKEN: "", CI: "1" };
const local = ["--local", "--persist-to", path.join(state, "db")];
writeFileSync(path.join(state, "env"), 'CONTACT_PEPPER="loo"\n');
if (spawnSync("npx", ["wrangler", "d1", "migrations", "apply", "poopalz", ...local], { cwd: api, env, stdio: "ignore" }).status !== 0) throw new Error("The migrations didn't apply.");
const worker = spawn("npx", ["wrangler", "dev", ...local, "--ip", "127.0.0.1", "--port", String(PORT), "--env-file", path.join(state, "env")], { cwd: api, env, detached: true, stdio: "ignore" });
const stop = () => { try { process.kill(-worker.pid, "SIGTERM"); } catch {} rmSync(state, { recursive: true, force: true }); };
process.on("exit", stop);
for (const signal of ["SIGINT", "SIGTERM"]) process.on(signal, () => process.exit(1));

let ip = 0;
async function call(method, where, token, body) {
  const res = await fetch(base + where, {
    method, body: body && JSON.stringify(body),
    headers: { "content-type": "application/json", "cf-connecting-ip": `10.9.${ip >> 8}.${ip++ & 255}`, ...(token && { authorization: `Bearer ${token}` }) },
  });
  const text = await res.text();
  if (!res.ok) throw new Error(`${method} ${where}: ${res.status} ${text}`);
  return JSON.parse(text);
}

function enter(drop, token, heard) {
  return new Promise((resolve, reject) => {
    const line = new WebSocket(`${base.replace("http", "ws")}/v1/drops/${drop}/play`, { headers: { authorization: `Bearer ${token}` } });
    line.onmessage = ({ data }) => heard(JSON.parse(data), data.length);
    line.onopen = () => resolve(line);
    line.onerror = () => reject(new Error("The door didn't open."));
  });
}

const part = (sorted, p) => (sorted.length ? sorted[Math.min(sorted.length - 1, Math.floor(sorted.length * p))] : 0);

async function crowd(many) {
  const people = [];
  for (let i = 0; i < many; i++) people.push(await call("POST", "/v1/accounts", null, { name: `Pal ${i}` }));
  for (const pal of people.slice(1)) await call("POST", "/v1/pals", pal.token, { inviteCode: people[0].inviteCode });
  const { drop } = await call("POST", "/v1/drops", people[0].token, { type: "goodOl", ...(many > 1 ? { to: "all" } : { to: "all" }) });
  const sent = new Map();
  let [times, gotten, bytes, entered] = [[], 0, 0, 0];
  const lines = [];
  const doors = performance.now();
  for (const pal of people) {
    lines.push(await enter(drop.id, pal.token, (message, size) => {
      bytes += size;
      if (message.t === "put") { gotten++; times.push(performance.now() - sent.get(`${message.thing.id}`)); }
    }));
  }
  entered = (performance.now() - doors) / many;
  bytes = 0;
  const start = performance.now();
  let chucked = 0;
  await Promise.all(lines.map(async (line, seat) => {
    await sleep(Math.random() * (1000 / rate));
    while (performance.now() - start < seconds * 1000) {
      const id = (chucked++).toString(16).padStart(8, "0");
      sent.set(id, performance.now());
      line.send(JSON.stringify({ t: "put", chucked: true, thing: { id, kind: "goodOl", n: 1, by: seat, x: 0.5, y: 1, vx: 0.1, vy: -2, held: false, age: 0 } }));
      await sleep(1000 / rate);
    }
  }));
  const took = (performance.now() - start) / 1000;
  await sleep(1500);
  times.sort((a, b) => a - b);
  const due = chucked * (many - 1);
  for (const line of lines) line.send(JSON.stringify({ t: "bye" }));
  await sleep(300);
  return {
    people: many,
    "in the room, ms each": Math.round(entered),
    "chucked a second": Math.round(chucked / took),
    "to each phone a second": Math.round(gotten / many / took),
    "KB a second each": +(bytes / many / took / 1024).toFixed(1),
    "sent by the room a second": Math.round(gotten / took),
    "ms to arrive, half": +part(times, 0.5).toFixed(1),
    "ms, 95 in 100": +part(times, 0.95).toFixed(1),
    "ms, worst": +(times.at(-1) ?? 0).toFixed(1),
    "never arrived": due - gotten,
    "seconds before one is chucked again": +(MOST / (chucked / took)).toFixed(1),
  };
}

for (let i = 0; ; i++) {
  try { await fetch(base); break; } catch { if (i > 240) throw new Error("The API never came up."); await sleep(250); }
}
const rows = [];
for (const many of crowds) rows.push(await crowd(many));
console.table(rows);
process.exit(0);
