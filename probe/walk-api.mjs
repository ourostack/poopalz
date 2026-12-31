// The API for the two-phone walk: the real Worker on this computer, with an empty database of its own.
// It adds the few things a local Worker lacks. GET /code?to=<email> gives the walk the sign-in code from the email the
// local Worker prints instead of sending, and GET /code?to=<number> the one it would have texted. GET /device answers 200 once a phone has registered for pushes. And /apns passes the Worker's own signed pushes to Apple's sandbox unchanged,
// because the local runtime can't speak HTTP/2, which Apple requires.
//
//   node scripts/walk-api.mjs        # the API on :8791; GET :8790/ready answers 200 once it's up
//
// With WALK_FILMS set to a folder, GET /film/start films every booted simulator of the walk into it, and GET /film/stop
// finishes the films.
//
// The phones reach the API through a wire this holds. GET /signal/off cuts it and GET /signal/on mends it. Then GET /dropped
// answers 200 once a drop has arrived, with how many seconds after the mend that was.
//
// A test keeps the app it drives awake in the background, where iOS would put it to sleep. GET /sleep/<simulator> stops
// Poopalz on that simulator from running at all, and GET /wake/<simulator> lets it carry on.
//
// Without a key for Apple's pushes, it stands in for Apple: GET /phone/<name> gives that person a pretend phone, and GET /pings
// answers with how many pushes pretend phones have been sent. GET /banner/<simulator> shows the newest one on that simulator
// as it was sent, once, and answers with its words.
//
// A walk gives it ports of its own in OURO_BACKEND_PORT (this helper) and OURO_BACKEND_PORT_2 (the API).
//
// APNS_KEY_P8, APNS_KEY_ID and APNS_TEAM_ID in the environment send pushes to real phones. It never touches production.
import { spawn, spawnSync } from "node:child_process";
import { generateKeyPairSync } from "node:crypto";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import http from "node:http";
import http2 from "node:http2";
import net from "node:net";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { slow, slowWire } from "./slow-wire.mjs";

const APPLE = "https://api.sandbox.push.apple.com";
const [HELPER, API] = [Number(process.env.OURO_BACKEND_PORT ?? 8790), Number(process.env.OURO_BACKEND_PORT_2 ?? 8791)];

/** Reads the Worker's output line by line: the newest code emailed to each address, and whether a phone registered for pushes. */
export function codeReader() {
  const codes = new Map();
  let [rest, to] = ["", null];
  return {
    codes,
    device: false,
    dropped: null,
    read(text) {
      const lines = (rest + text).split("\n");
      rest = lines.pop();
      for (const line of lines) {
        to = /^To: (\S+)$/.exec(line.trim())?.[1] ?? to;
        const code = /^Subject: (\d{6}) is your /.exec(line.trim())?.[1];
        if (code && to) codes.set(to, code);
        if (line.includes("POST /v1/devices 201")) this.device = true;
        if (line.includes("POST /v1/drops 201")) this.dropped = Date.now();
      }
    },
  };
}

/** Passes everything between two ports on this computer, until it's cut. A cut one refuses everybody. */
export function wire(from, to) {
  const ends = new Set();
  const server = net.createServer((phone) => {
    const api = net.connect(to, "127.0.0.1");
    for (const [end, other] of [[phone, api], [api, phone]]) {
      ends.add(end);
      end.on("error", () => {});
      end.on("close", () => { ends.delete(end); other.destroy(); });
      end.pipe(other);
    }
  });
  return {
    mend: () => new Promise((resolve, reject) => { server.once("error", reject).listen(from, "127.0.0.1", resolve); }),
    cut: () => new Promise((resolve) => { server.close(resolve); for (const end of ends) end.destroy(); }),
  };
}

/** Poopalz's own process on one simulator, from what `ps -axo pid=,command=` prints. */
export function appOn(simulator, list) {
  return list.split("\n").filter((line) => line.includes(`/Devices/${simulator}/`) && /\/Poopalz\.app\/Poopalz(\s|$)/.test(line)).map((line) => parseInt(line, 10));
}

/** Gives whoever has this name a phone that can be pinged. It answers with one row when there's somebody to give it to. */
export const pretendPhone = (name) => `INSERT INTO devices (apns_token, account_id, environment, updated_at) SELECT lower(hex(randomblob(32))), id, 'sandbox', datetime('now') FROM accounts WHERE name = '${name}' RETURNING apns_token`;

const freePort = () => new Promise((resolve) => { const server = net.createServer().listen(0, "127.0.0.1", () => { const { port } = server.address(); server.close(() => resolve(port)); }); });

/** Films the walk's simulators, each to its own file. Does nothing without a folder, and a film that fails stops nothing. */
export function camera(folder, { list = () => spawnSync("xcrun", ["simctl", "list", "devices", "booted", "-j"], { encoding: "utf8" }).stdout, start = spawn } = {}) {
  let films = [];
  return {
    async start() {
      if (!folder || films.length) return;
      mkdirSync(folder, { recursive: true });
      const phones = Object.values(JSON.parse(list()).devices).flat().filter((phone) => phone.name.startsWith("two-phones-"));
      films = phones.map((phone) => {
        const file = path.join(folder, `${phone.name.replace(/-\d+$/, "")}.mp4`);
        const film = start("xcrun", ["simctl", "io", phone.udid, "recordVideo", "--codec=h264", "--force", file], { stdio: ["ignore", "ignore", "pipe"] });
        const rolling = new Promise((resolve) => {
          film.stderr.on("data", (text) => { console.log(`film ${phone.name}: ${String(text).trim()}`); if (/started/i.test(String(text))) resolve(); });
          film.on("exit", resolve);
          film.on("error", resolve);
        });
        return { film, rolling, done: new Promise((resolve) => { film.on("exit", resolve); film.on("error", resolve); }) };
      });
      await Promise.race([Promise.all(films.map((one) => one.rolling)), new Promise((resolve) => setTimeout(resolve, 30_000).unref())]);
    },
    async stop() {
      const ending = films;
      films = [];
      // Interrupting it is how recordVideo is told to finish the file.
      for (const { film } of ending) film.kill("SIGINT");
      await Promise.race([Promise.all(ending.map((one) => one.done)), new Promise((resolve) => setTimeout(resolve, 30_000).unref())]);
    },
  };
}

/** Sends one push to Apple over HTTP/2 and gives back its answer. Only the headers APNs reads are passed on. */
function relay(device, headers, body) {
  return new Promise((resolve, reject) => {
    const apple = http2.connect(APPLE);
    apple.on("error", reject);
    const passed = Object.fromEntries(Object.entries(headers).filter(([name]) => name === "authorization" || name.startsWith("apns-")));
    const request = apple.request({ ":method": "POST", ":path": `/3/device/${device}`, ...passed });
    let [status, answer] = [0, ""];
    request.setTimeout(20_000, () => request.destroy(new Error("Apple took over 20 s to answer")));
    request.on("response", (head) => { status = head[":status"]; });
    request.on("data", (chunk) => { answer += chunk; });
    request.on("end", () => { apple.close(); resolve({ status, answer }); });
    request.on("error", (error) => { apple.destroy(); reject(error); });
    request.end(body);
  });
}

async function main() {
  const api = path.join(path.dirname(fileURLToPath(import.meta.url)), "..", "api");
  const state = mkdtempSync(path.join(tmpdir(), "poopalz-walk-"));
  const secrets = path.join(state, "env");
  const names = ["APNS_KEY_P8", "APNS_KEY_ID", "APNS_TEAM_ID"].filter((name) => process.env[name]);
  const madeUp = { APNS_KEY_P8: generateKeyPairSync("ec", { namedCurve: "P-256" }).privateKey.export({ type: "pkcs8", format: "pem" }), APNS_KEY_ID: "WALKWALK00", APNS_TEAM_ID: "WALKWALK00" };
  const values = Object.entries(names.length ? Object.fromEntries(names.map((name) => [name, process.env[name]])) : madeUp).map(([name, value]) => `${name}="${value.replace(/\r?\n/g, "\\n")}"`);
  // In a file only this user can read, never on a command line, where any process could see the key.
  writeFileSync(secrets, [`CONTACT_PEPPER="walk"`, `APNS_RELAY="http://127.0.0.1:${HELPER}/apns"`, `TEXT_RELAY="http://127.0.0.1:${HELPER}/texts"`, ...["TWILIO_KEY_SID", "TWILIO_KEY_SECRET", "TWILIO_VERIFY_SERVICE"].map((name) => `${name}="walk"`), ...values, ""].join("\n"), { mode: 0o600 });
  const env = { ...process.env, CLOUDFLARE_API_TOKEN: "", CI: "1" };
  for (const name of names) delete env[name];
  const pretends = names.length === 0;

  const local = ["--local", "--persist-to", path.join(state, "db")];
  const migrated = spawnSync("npx", ["wrangler", "d1", "migrations", "apply", "poopalz", ...local], { cwd: api, env, stdio: "inherit" });
  if (migrated.status !== 0) { rmSync(state, { recursive: true, force: true }); process.exit(1); }

  const reader = codeReader();
  const inside = await freePort();
  const signal = process.env.SLOW_LOG ? slowWire(API, inside) : wire(API, inside);
  await signal.mend();
  let [mended, pings, newest] = [0, 0, null];
  const films = camera(process.env.WALK_FILMS);
  const worker = spawn("npx", ["wrangler", "dev", ...local, "--ip", "127.0.0.1", "--port", String(inside), "--env-file", secrets], { cwd: api, env, detached: true, stdio: ["ignore", "pipe", "inherit"] });
  worker.stdout.setEncoding("utf8").on("data", (text) => { process.stdout.write(text); reader.read(text); });

  const helper = http.createServer(async (request, response) => {
    const url = new URL(request.url, "http://walk");
    const answer = (status, body = "") => { response.writeHead(status); response.end(body); };
    if (url.pathname === "/ready") return fetch(`http://127.0.0.1:${API}/`).then(() => answer(200), () => answer(503));
    if (url.pathname === "/code") {
      const code = reader.codes.get(url.searchParams.get("to"));
      return code ? answer(200, code) : answer(404);
    }
    if (url.pathname === "/film/start") return films.start().then(() => answer(200), (error) => { console.error(error); answer(500); });
    if (url.pathname === "/film/stop") return films.stop().then(() => answer(200));
    if (url.pathname === "/signal/off") return signal.cut().then(() => { reader.dropped = null; answer(200); });
    if (url.pathname === "/signal/on") return signal.mend().then(() => { mended = Date.now(); answer(200); }, (error) => { console.error(error); answer(500); });
    if (url.pathname === "/dropped") {
      if (!reader.dropped) return answer(404);
      const took = String(Math.round((reader.dropped - mended) / 1000));
      console.log(`walk: the drop came ${took} s after the signal`);
      return answer(200, took);
    }
    const nap = /^\/(sleep|wake)\/([0-9A-F-]{36})$/.exec(url.pathname);
    if (nap) {
      const apps = appOn(nap[2], spawnSync("ps", ["-axo", "pid=,command="], { encoding: "utf8", maxBuffer: 1 << 26 }).stdout);
      if (apps.length !== 1) return answer(404);
      process.kill(apps[0], nap[1] === "sleep" ? "SIGSTOP" : "SIGCONT");
      const state = spawnSync("ps", ["-o", "stat=", "-p", String(apps[0])], { encoding: "utf8" }).stdout.trim();
      console.log(`walk: ${nap[1]} ${apps[0]}, now ${state}`);
      return answer(200, state);
    }
    const whose = /^\/phone\/([A-Za-z]+)$/.exec(url.pathname)?.[1];
    if (whose && pretends) {
      const made = spawnSync("npx", ["wrangler", "d1", "execute", "poopalz", ...local, "--json", "--command", pretendPhone(whose)], { cwd: api, env, encoding: "utf8" });
      if (made.status !== 0) console.error(made.stdout, made.stderr);
      return answer(made.status === 0 && JSON.parse(made.stdout)[0].results.length === 1 ? 200 : 404);
    }
    if (url.pathname === "/pings") return pings ? answer(200, String(pings)) : answer(404);
    const shown = /^\/banner\/([0-9A-F-]{36})$/.exec(url.pathname)?.[1];
    if (shown) {
      if (!newest) return answer(404);
      const push = newest;
      newest = null;
      const put = spawnSync("xcrun", ["simctl", "push", shown, "com.poopalz.app", "-"], { input: push, encoding: "utf8" });
      console.log(`walk: showed it on ${shown}: ${put.status} ${put.stdout}${put.stderr}`);
      return put.status === 0 ? answer(200, JSON.parse(push).aps.alert.body) : answer(500);
    }
    const d1 = (sql) => {
      const ran = spawnSync("npx", ["wrangler", "d1", "execute", "poopalz", ...local, "--json", "--command", sql], { cwd: api, env, encoding: "utf8" });
      if (ran.status !== 0) { console.error(ran.stdout, ran.stderr); return null; }
      return JSON.parse(ran.stdout)[0].results;
    };
    // The backup as another phone of theirs would have left it, with a key this phone doesn't hold.
    if (url.pathname === "/lose-key") {
      const rows = d1("UPDATE gut_logs SET key_id = '0123456789abcdef', version = version + 1 RETURNING version, key_id");
      console.log(`PROBE: key lost ${JSON.stringify(rows)}`);
      return answer(rows?.length === 1 ? 200 : 404);
    }
    if (url.pathname === "/log") {
      const rows = d1("SELECT version, key_id FROM gut_logs");
      return rows ? answer(200, rows.length === 0 ? "no backup on the server" : rows[0].key_id === "0123456789abcdef" ? "the old backup is on the server" : "a new backup is on the server") : answer(500);
    }
    if (url.pathname === "/slow/on") { slow.on(); return answer(200); }
    if (url.pathname === "/slow/holding") return answer(slow.holding ? 200 : 404);
    if (url.pathname === "/slow/deleted") return answer(slow.deletes && slow.holding ? 200 : 404);
    if (url.pathname === "/slow/off") return answer(slow.off() ? 200 : 404);
    if (url.pathname.startsWith("/note/")) { console.log(`PROBE: ${decodeURIComponent(url.pathname.slice(6))}`); return answer(200); }
    if (url.pathname === "/device") return answer(reader.device ? 200 : 404);
    if (url.pathname.startsWith("/texts/")) {
      let sent = "";
      for await (const chunk of request) sent += chunk;
      const text = new URLSearchParams(sent);
      if (text.has("CustomCode")) reader.codes.set(text.get("To"), text.get("CustomCode"));
      return answer(200, "{}");
    }
    const device = /^\/apns\/3\/device\/([0-9a-f]+)$/.exec(url.pathname)?.[1];
    if (request.method !== "POST" || !device) return answer(404);
    let body = "";
    for await (const chunk of request) body += chunk;
    if (pretends) {
      pings += 1;
      if (JSON.parse(body).aps?.alert) newest = body;
      console.log(`walk: push ${pings} to a pretend phone: ${JSON.stringify(JSON.parse(body).aps?.alert ?? "a silent push")}`);
      return answer(200);
    }
    try {
      const sent = await relay(device, request.headers, body);
      console.log(`walk: Apple answered ${sent.status} ${sent.answer} to ${JSON.stringify(JSON.parse(body).aps?.alert ?? "a silent push")}`);
      answer(sent.status, sent.answer);
    } catch (error) {
      console.error(`walk: Apple couldn't be reached: ${error.message}`);
      answer(502);
    }
  }).listen(HELPER, "127.0.0.1");

  let stopping = false;
  const stop = async (code) => {
    if (stopping) return;
    stopping = true;
    await films.stop();
    helper.close();
    // The whole group: npx starts wrangler, which starts the runtime.
    try { process.kill(-worker.pid, "SIGTERM"); } catch {}
    rmSync(state, { recursive: true, force: true });
    process.exit(code);
  };
  worker.on("exit", (code) => stop(code || 1));
  helper.on("error", (error) => { console.error(error.message); stop(1); });
  for (const end of ["SIGINT", "SIGTERM", "SIGHUP"]) process.on(end, () => stop(0));
}

if (process.argv[1] === fileURLToPath(import.meta.url)) await main();
