// Riley without a phone, for the walk where a pal comes in from a real push (TwoPhones/testPalComesInByPush): invites Jordan, then
// drops three through the same API the app uses. Riley stays on the screen for the first two and leaves the third at once.
// scripts/two-phones.py runs it as phone B.
import { spawnSync } from "node:child_process";
import { existsSync, readFileSync, renameSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";
import { signUp } from "./walk-sign-up.mjs";

const { OURO_PHONES_DIR: dir, OURO_BACKEND_PORT: helper, OURO_BACKEND_PORT_2: port } = process.env;
if (!dir || !port) throw new Error("Run this through scripts/two-phones.py, as phone B.");
const base = `http://127.0.0.1:${port}`;

function post(name, value = "") {
  const file = join(dir, `B.${name}.signal`);
  writeFileSync(`${file}.new`, value);
  renameSync(`${file}.new`, file);
  console.log(`posted ${name}`);
}

async function hear(name, seconds = 900) {
  const file = join(dir, `A.${name}.signal`);
  for (const end = Date.now() + seconds * 1000; Date.now() < end; await sleep(250)) {
    const ended = existsSync(join(dir, "A.ended"));
    if (existsSync(file)) return readFileSync(file, "utf8");
    if (ended) throw new Error(`Jordan's test ended without posting ${name}. Read its result first.`);
  }
  throw new Error(`Jordan's test did not post ${name} within ${seconds} seconds.`);
}

let token;
async function api(method, path, body) {
  const res = await fetch(`${base}${path}`, {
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

/** Drops one and stays in its loo, as the app does. */
async function drop(type) {
  const { drop: { id } } = await api("POST", "/v1/drops", { type, to: "all", loo: "anyone" });
  const heard = [];
  const line = new WebSocket(`ws://127.0.0.1:${port}/v1/drops/${encodeURIComponent(id)}/play?loo=anyone`, { headers: { authorization: `Bearer ${token}` } });
  line.addEventListener("message", (event) => { if (event.data !== "pong") heard.push(JSON.parse(event.data)); });
  await new Promise((resolve, reject) => { line.addEventListener("open", resolve); line.addEventListener("error", reject); });
  const pinging = setInterval(() => line.send("ping"), 10_000);
  return {
    async hears(what, matches, seconds = 300) {
      for (const end = Date.now() + seconds * 1000; Date.now() < end; await sleep(100)) {
        if (heard.some(matches)) return console.log(`Riley heard ${what}`);
      }
      throw new Error(`Riley never heard ${what}. Heard: ${JSON.stringify(heard)}`);
    },
    leave() {
      clearInterval(pinging);
      line.send(JSON.stringify({ t: "bye" }));
      line.close();
    },
  };
}

/** Jordan, in a message that says who is here. */
const jordan = (message) => message.people?.find((one) => one.name === "Jordan");

async function jordans(type) {
  const { items } = await api("GET", "/v1/feed");
  if (items.filter((item) => !item.mine && item.type === type).length !== 1) throw new Error(`Riley's feed should have one ${type} drop of Jordan's: ${JSON.stringify(items)}`);
}

/** A push starts a closed app without the walk's launch arguments, so the simulator remembers which API it talks to. */
function rememberTheAPI() {
  const simctl = (...args) => {
    const run = spawnSync("xcrun", ["simctl", ...args], { encoding: "utf8" });
    if (run.status !== 0) throw new Error(`simctl ${args[0]} failed: ${run.stderr}`);
    return run.stdout;
  };
  const phones = Object.values(JSON.parse(simctl("list", "devices", "booted", "-j")).devices).flat().filter((phone) => phone.name.startsWith("two-phones-"));
  if (phones.length !== 1) throw new Error(`Expected one simulator of this walk, found ${phones.length}.`);
  simctl("spawn", phones[0].udid, "defaults", "write", "com.poopalz.app", "PoopalzAPIBase", base);
}

const me = await signUp(api, helper, "Riley");
token = me.token;
post("invite", me.inviteCode);

await hear("away");
let screen = await drop("goodOl");
await screen.hears("Jordan come in", (message) => jordan(message), 600);
await hear("chucked");
await screen.hears("Jordan's chuck", (message) => message.t === "put" && message.thing.by !== 0);
await screen.hears("Jordan's beer", (message) => jordan(message)?.kind === "beer");
await hear("me-too");
await jordans("beer");
screen.leave();
post("left");

await hear("closed");
rememberTheAPI();
screen = await drop("coffee");
await screen.hears("Jordan come in from a closed app", (message) => jordan(message), 600);
await hear("away-again");
screen.leave();

screen = await drop("spicy");
screen.leave();
post("gone");
await hear("done");
await jordans("gassy");
