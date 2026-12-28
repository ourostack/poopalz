// How a loo holds up as more people come in: fake phones, with the app's own rules, against the real Worker on this computer.
//
//   node scripts/full-loo.mjs [--people 2,3,8,30] [--seconds 10] [--each tap|pour|drag] [--delay 100]
//
// Everybody is at it at once on a screen that's already full, the worst a loo can get. `tap` is 3 a second each, `pour`
// is a finger held down, and `drag` carries a thing about. `--delay` is how many milliseconds a message takes each way.
// It says how long a touch takes to reach the others, how many throws are cut short before they land and by whom,
// whether every phone ends with the same picture, and how long everybody takes to come back after all being cut off.
// The database is new and thrown away, and nothing here touches production.
import { spawn, spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { setTimeout as sleep } from "node:timers/promises";
import { fileURLToPath } from "node:url";

const option = (name, or) => { const at = process.argv.indexOf(`--${name}`); return at < 0 ? or : process.argv[at + 1]; };
const crowds = option("people", "2,3,8,30").split(",").map(Number);
const seconds = Number(option("seconds", 10));
const each = option("each", "tap");
const delay = Number(option("delay", 100));
// As in Play.swift and PlayRoom.swift.
const MOST = 120;
const share = (people) => Math.min(60, Math.max(4, Math.floor(MOST / people)));
const every = { tap: () => 333, pour: (people) => Math.max(110, 25 * people), drag: (people) => Math.max(60, 15 * people) }[each];
const FLIGHT = 1500;
const PORT = Number(process.env.OURO_BACKEND_PORT_2 ?? 8797);
const base = `http://127.0.0.1:${PORT}`;

const api = path.join(path.dirname(fileURLToPath(import.meta.url)), "..", "api");
const state = mkdtempSync(path.join(tmpdir(), "poopalz-loo-"));
const env = { ...process.env, CLOUDFLARE_API_TOKEN: "", CI: "1" };
const local = ["--local", "--persist-to", path.join(state, "db")];
writeFileSync(path.join(state, "env"), 'CONTACT_PEPPER="loo"\n');
if (spawnSync("npx", ["wrangler", "d1", "migrations", "apply", "poopalz", ...local], { cwd: api, env, stdio: "ignore" }).status !== 0) throw new Error("The migrations didn't apply.");
// Everybody has signed in already: a proof each, to make their account with.
const sha256 = (text) => createHash("sha256").update(text).digest("hex");
const proofs = Array.from({ length: crowds.reduce((all, many) => all + many, 0) }, (_, i) => `proof-${i}`);
writeFileSync(path.join(state, "proofs.sql"), `INSERT INTO proofs (token_hash, kind, subject, expires_at) VALUES ${proofs.map((proof, i) => `('${sha256(proof)}', 'email', 'pal${i}@example.com', '2999-01-01T00:00:00.000Z')`).join(", ")};`);
if (spawnSync("npx", ["wrangler", "d1", "execute", "poopalz", ...local, "--file", path.join(state, "proofs.sql")], { cwd: api, env, stdio: "ignore" }).status !== 0) throw new Error("The sign-ins weren't saved.");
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

const pick = (list) => list[Math.floor(Math.random() * list.length)];

/** A phone in the loo, with PlayField's rules for what it keeps and what it throws. */
class Phone {
  things = new Map();
  people = [];
  bytes = 0;
  arrivals = [];
  cutShort = { mine: 0, others: 0 };
  constructor(pal, drop) { Object.assign(this, { pal, drop }); }

  enter() {
    return new Promise((resolve, reject) => {
      const url = `${base.replace("http", "ws")}/v1/drops/${this.drop}/play?loo=anyone`;
      const line = (this.line = new WebSocket(url, { headers: { authorization: `Bearer ${this.pal.token}`, "cf-connecting-ip": `10.8.0.${this.pal.i}` } }));
      line.onmessage = async ({ data }) => {
        this.bytes += data.length;
        if (delay) await sleep(delay);
        this.hear(JSON.parse(data));
        if (data.startsWith('{"t":"hi"')) resolve(this);
      };
      line.onerror = () => reject(new Error("The door didn't open."));
    });
  }
  async say(message) {
    if (delay) await sleep(delay);
    if (this.line.readyState === 1) this.line.send(JSON.stringify(message));
  }
  hear(message) {
    if (message.people) this.people = message.people;
    if (message.t === "hi") {
      this.seat = message.you;
      this.f = message.f;
      this.tell([...this.things.values()].filter((thing) => thing.by === this.seat));
    }
    if (message.t === "hand") this.tell([...this.things.values()], message.to);
    if (message.t === "put") {
      this.put(message.thing);
      const at = sent.get(`${message.thing.id} ${message.thing.n} ${message.thing.by}`);
      if (at) this.arrivals.push(performance.now() - at);
    }
    if (message.t === "all") message.things.forEach((thing) => this.put(thing));
  }
  tell(things, to) {
    for (let i = 0; i < things.length; i += 30) this.say({ t: "all", things: things.slice(i, i + 30), to });
  }
  put(thing) {
    const last = this.things.get(thing.id);
    if (last && (last.n > thing.n || (last.n === thing.n && last.by >= thing.by))) return;
    // Taken again while it was still in the air.
    if (last?.thrown && performance.now() - last.thrown < FLIGHT) this.cutShort[thing.by === last.by ? "mine" : "others"]++;
    this.things.delete(thing.id);
    this.things.set(thing.id, { ...thing, thrown: undefined, ...(thing.by === this.seat && !thing.held && { thrown: performance.now() }) });
  }
  again() {
    const free = [...this.things.values()].filter((thing) => !thing.held);
    const mine = free.filter((thing) => thing.by === this.seat);
    if (mine.length >= share(this.people.length)) return mine[0];
    if (this.things.size < MOST) return undefined;
    const seats = this.people.map((one) => one.seat);
    const left = free.filter((thing) => !seats.includes(thing.by));
    if (left.length) return pick(left);
    return pick(Object.values(Object.groupBy(free, (thing) => thing.by)).sort((a, b) => b.length - a.length)[0]);
  }
  touch(over, chucked) {
    const { thrown, ...thing } = { kind: "goodOl", n: 1, by: this.seat, x: 0.5, y: 1, vx: 0.1, vy: -2, held: false, age: 0, f: this.f, ...over };
    this.put(thing);
    sent.set(`${thing.id} ${thing.n} ${thing.by}`, performance.now());
    touches++;
    this.say({ t: "put", thing, ...(chucked && { chucked: true }) });
  }
  chuck() {
    const last = this.again();
    this.touch({ id: last?.id ?? Math.floor(Math.random() * 2 ** 32).toString(16).padStart(8, "0"), n: (last?.n ?? 0) + 1 }, true);
  }
  drag() {
    let mine = [...this.things.values()].find((thing) => thing.held && thing.by === this.seat);
    if (!mine) mine = pick([...this.things.values()].filter((thing) => !thing.held));
    if (mine) this.touch({ ...mine, n: mine.n + 1, by: this.seat, held: Math.random() > 0.1, x: Math.random() });
  }
  get picture() { return [...this.things.values()].map(({ id, n, by }) => `${id} ${n} ${by}`).sort().join(); }
}

const part = (sorted, p) => (sorted.length ? sorted[Math.min(sorted.length - 1, Math.floor(sorted.length * p))] : 0);
let sent = new Map();
let touches = 0;

async function crowd(many) {
  const pals = [];
  for (let i = 0; i < many; i++) pals.push({ i, ...(await call("POST", "/v1/accounts", null, { name: `Pal ${i}`, proof: proofs.pop() })) });
  for (const pal of pals.slice(1)) await call("POST", "/v1/pals", pal.token, { inviteCode: pals[0].inviteCode });
  // The first one knows everybody and is in there. Then the rest all send at the same moment.
  const drops = [await call("POST", "/v1/drops", pals[0].token, { type: "goodOl", to: "all", loo: "anyone" })];
  drops.push(...(await Promise.all(pals.slice(1).map((pal) => call("POST", "/v1/drops", pal.token, { type: "goodOl", to: "all", loo: "anyone" })))));
  const phones = pals.map((pal, i) => new Phone(pal, drops[i].drop.id));
  await Promise.all(phones.map((phone) => phone.enter()));
  await sleep(500 + 2 * delay);
  const together = Math.min(...phones.map((phone) => phone.people.length));
  // A full screen first.
  for (let i = 0; i < 60; i++) { for (const phone of phones) if (i < share(many)) phone.chuck(); await sleep(60); }
  await sleep(FLIGHT + 2 * delay);
  for (const phone of phones) Object.assign(phone, { bytes: 0, arrivals: [], cutShort: { mine: 0, others: 0 } });
  touches = 0;
  const start = performance.now();
  await Promise.all(phones.map(async (phone) => {
    await sleep(Math.random() * every(many));
    while (performance.now() - start < seconds * 1000) {
      if (each === "drag") phone.drag(); else phone.chuck();
      await sleep(every(many));
    }
  }));
  const took = (performance.now() - start) / 1000;
  await sleep(1500 + 2 * delay);
  const times = phones.flatMap((phone) => phone.arrivals).sort((a, b) => a - b);
  const cut = (whose) => phones.reduce((sum, phone) => sum + phone.cutShort[whose], 0);
  const bytes = phones.reduce((sum, phone) => sum + phone.bytes, 0);
  const pictures = () => new Set(phones.map((phone) => phone.picture)).size;
  const same = pictures();
  // The server restarts under them: everybody is cut off, and comes back at once.
  for (const phone of phones) phone.line.close();
  await sleep(300);
  const away = performance.now();
  await Promise.all(phones.map((phone) => phone.enter()));
  const back = performance.now() - away;
  await sleep(1000 + 2 * delay);
  const row = {
    people: many,
    "in one loo": together,
    "touches a second": Math.round(touches / took),
    "KB a second each": +(bytes / many / took / 1024).toFixed(1),
    "ms to arrive, half": Math.round(part(times, 0.5)),
    "ms, 95 in 100": Math.round(part(times, 0.95)),
    "ms, worst": Math.round(times.at(-1) ?? 0),
    "never arrived": touches * (many - 1) - times.length,
    "% cut short by you": +((100 * cut("mine")) / touches).toFixed(1),
    "% by somebody else": +((100 * cut("others")) / touches).toFixed(1),
    "things": phones[0].things.size,
    "pictures": same,
    "all back, ms": Math.round(back),
    "pictures then": pictures(),
  };
  for (const phone of phones) phone.say({ t: "bye" });
  await sleep(500 + delay);
  return row;
}

for (let i = 0; ; i++) {
  try { await fetch(base); break; } catch { if (i > 240) throw new Error("The API never came up."); await sleep(250); }
}
const rows = [];
for (const many of crowds) {
  sent = new Map();
  rows.push(await crowd(many));
}
console.log(`Everybody ${{ tap: "tapping", pour: "holding a finger down", drag: "dragging" }[each]}, ${delay} ms each way.`);
console.table(rows);
process.exit(0);
