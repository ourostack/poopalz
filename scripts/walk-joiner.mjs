// Jordan without a phone, for a walk with one simulator: joins Riley's invite, then reacts to Riley's drop, through the
// same API the app uses. scripts/two-phones.py runs it as phone B, and it talks to Riley's test the way testJoiner does.
import { existsSync, readFileSync, renameSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";

const { OURO_PHONES_DIR: dir, OURO_BACKEND_PORT_2: port } = process.env;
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
({ token } = await api("POST", "/v1/accounts", { name: "Jordan" }));
await api("POST", "/v1/pals", { inviteCode });
post("joined");
post("away");

await hear("dropped");
const drop = (await api("GET", "/v1/feed")).items.find((item) => !item.mine);
if (!drop) throw new Error("Riley's drop isn't in Jordan's feed.");
await api("POST", `/v1/drops/${encodeURIComponent(drop.id)}/reactions`, { emoji: "🔥" });
post("reacted");
await hear("done");
