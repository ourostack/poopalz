// Jordan without a phone, for a walk with one simulator: joins Riley's invite, messes about in Riley's loo, then reacts to Riley's drop, through the
// same API the app uses. scripts/two-phones.py runs it as phone B, and it talks to Riley's test the way testJoiner does.
import { existsSync, readFileSync, renameSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";
import { signUp } from "./walk-sign-up.mjs";

const { OURO_PHONES_DIR: dir, OURO_BACKEND_PORT: helper, OURO_BACKEND_PORT_2: port } = process.env;
if (!dir || !port) throw new Error("Run this through scripts/two-phones.py, as phone B.");

function post(name) {
  const file = join(dir, `B.${name}.signal`);
  writeFileSync(`${file}.new`, "");
  renameSync(`${file}.new`, file);
  console.log(`posted ${name}`);
}

async function hear(name, seconds = 600) {
  const file = join(dir, `A.${name}.signal`);
  for (const end = Date.now() + seconds * 1000; Date.now() < end; await sleep(250)) {
    const ended = existsSync(join(dir, "A.ended"));
    if (existsSync(file)) return readFileSync(file, "utf8");
    if (ended) throw new Error(`Riley's test ended without posting ${name}. Read its result first.`);
  }
  throw new Error(`Riley's test did not post ${name} within ${seconds} seconds.`);
}

let token;
async function api(method, path, body) {
  const res = await fetch(`http://127.0.0.1:${port}${path}`, {
    method,
    headers: { "content-type": "application/json", ...(token && { authorization: `Bearer ${token}` }) },
    body: body && JSON.stringify(body),
    signal: AbortSignal.timeout(30_000),
  });
  const text = await res.text();
  if (!res.ok) throw new Error(`${method} ${path} answered ${res.status}: ${text}`);
  console.log(`${method} ${path} answered ${res.status}`);
  return text ? JSON.parse(text) : undefined;
}

const inviteCode = await hear("invite");
({ token } = await signUp(api, helper, "Jordan"));
await api("POST", "/v1/pals", { inviteCode });
post("joined");
post("away");

await hear("dropped");
const drop = (await api("GET", "/v1/feed")).items.find((item) => !item.mine);
if (!drop) throw new Error("Riley's drop isn't in Jordan's feed.");
const heard = [];
/** Comes in to Riley's loo as an app from before loos does, so this walk covers those too. */
async function play() {
  const line = new WebSocket(`ws://127.0.0.1:${port}/v1/drops/${encodeURIComponent(drop.id)}/play`, { headers: { authorization: `Bearer ${token}` } });
  line.addEventListener("message", (event) => { if (event.data !== "pong") heard.push(JSON.parse(event.data)); });
  await new Promise((resolve, reject) => { line.addEventListener("open", resolve); line.addEventListener("error", reject); });
  const pinging = setInterval(() => line.send("ping"), 10_000);
  line.addEventListener("close", () => clearInterval(pinging));
  return line;
}
async function hears(what, matches) {
  for (const end = Date.now() + 60_000; Date.now() < end; await sleep(100)) if (heard.some(matches)) return;
  throw new Error(`Jordan never heard ${what}.`);
}
/** "id by n x,y", as the app tells it, is this touch. */
const isTouch = (words) => (message) => { const [id, by, n] = words.split(" "); return message.t === "put" && message.thing.id === id && message.thing.by === +by && message.thing.n === +n; };

let line = await play();
line.send(JSON.stringify({ t: "put", chucked: true, thing: { id: "0a1b2c3d", kind: "goodOl", n: 1, by: 1, x: 0.4, y: 1, vx: 0.2, vy: -2, held: false, age: 0 } }));
post("chucked");
await hears("Riley's fling", isTouch(await hear("flung")));
post("saw-it");
line.close();
line = await play();
post("back");
await hears("Riley after coming back", isTouch(await hear("chucked-again")));
// 🍕 is off the wheel now, and older apps still send it.
await api("POST", "/v1/drops", { type: "pizza", to: "all", with: drop.id });
post("me-too");
// An app from before loos hears no score.
await hear("scored");
post("saw-the-score");
await hears("that Riley left", (message) => message.t === "over");
await hear("left");
await api("POST", `/v1/drops/${encodeURIComponent(drop.id)}/reactions`, { emoji: "🔥" });
post("reacted");
await hear("done");
