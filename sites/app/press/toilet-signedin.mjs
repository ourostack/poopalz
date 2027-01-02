// The Toilet of somebody signed in. This browser keeps nothing yet, so the press stands in for what it would keep, and for our server.
const sam = { id: "SAM", name: "Sam", handle: "sam", signIns: ["email"] };
const bytes = (text) => Buffer.from(text).toString("base64");

/** Answers what the pages save and read, between the Swift and the app's own host, which says `unsupported` to all of it. */
function keep({ settings, keys }) {
  const real = WebAssembly.instantiateStreaming;
  const plain = (text) => Uint8Array.from(atob(text), (letter) => letter.charCodeAt(0));
  const held = Object.fromEntries(Object.entries(keys).map(([name, text]) => [name, plain(text)]));
  const unframed = (all) => {
    const view = new DataView(all.buffer, all.byteOffset, all.byteLength), parts = [];
    for (let at = 0; at < all.length; at += 4 + view.getUint32(at, true)) parts.push(all.slice(at + 4, at + 4 + view.getUint32(at, true)));
    return parts;
  };
  const framed = (parts) => {
    const all = new Uint8Array(parts.reduce((length, part) => length + 4 + part.length, 0));
    let at = 0;
    for (const part of parts) {
      new DataView(all.buffer).setUint32(at, part.length, true);
      all.set(part, at + 4);
      at += 4 + part.length;
    }
    return all;
  };
  const answer = (job, sent) => {
    const { key, value, bytes } = job.input;
    const missing = [{ error: "missing" }];
    switch (job.kind) {
      case "setting-read": return key in settings ? [{ value: settings[key] }] : missing;
      case "setting-write": settings[key] = value; return [{ value: null }];
      case "key-read": return key in held ? [{ value: 0 }, held[key]] : missing;
      case "key-write": held[key] = sent[bytes]; return [{ value: null }];
    }
  };
  WebAssembly.instantiateStreaming = async (...given) => {
    const { instance } = await real.apply(WebAssembly, given);
    const door = instance.exports, answers = {};
    let room = 0;
    const exports = {
      ...door,
      pages_room: (count) => (room = door.pages_room(count)),
      pages_on(count) {
        const message = JSON.parse(new TextDecoder().decode(unframed(new Uint8Array(door.memory.buffer, room, count).slice())[0]));
        if (message.type === "answer" && answers[message.id]) {
          const [result, ...bytes] = answers[message.id];
          const told = framed([new TextEncoder().encode(JSON.stringify({ ...message, result })), ...bytes]);
          new Uint8Array(door.memory.buffer, door.pages_room(told.length), told.length).set(told);
          count = told.length;
        }
        const length = door.pages_on(count);
        if (length < 0) return length;
        const [json, ...sent] = unframed(new Uint8Array(door.memory.buffer, door.pages_reply(), length).slice());
        for (const job of JSON.parse(new TextDecoder().decode(json)).jobs ?? []) answers[job.id] = answer(job, sent);
        return length;
      },
    };
    return { instance: { exports } };
  };
}

export default async function ({ page, wrong, see, picture }) {
  const now = new Date("2027-01-15T12:00:00Z"), ago = (minutes) => new Date(now.getTime() - minutes * 60_000).toISOString();
  const maya = { id: "MAYA", name: "Maya", handle: "maya" }, felix = { id: "FELIX", name: "Felix", handle: "felix" };
  const drop = (id, from, type, minutes, more = {}) => ({ id, from, type, at: ago(minutes), mine: from === sam, reactions: [], ...more });
  const first = [
    drop("a", maya, "spicy", 12, { words: "Never trust the green salsa.", here: true }),
    drop("b", { id: sam.id, name: sam.name, handle: sam.handle }, "goodOl", 130, { mine: true, reactions: [{ from: felix, emoji: "🔥", at: ago(120) }] }),
  ];
  const older = [drop("c", felix, "giant", 3 * 1440)];
  let online = true, holding;
  const asked = [];
  await page.route("https://api.poopalz.com/**", async (route) => {
    const request = route.request(), { pathname, searchParams } = new URL(request.url());
    const headers = { "access-control-allow-origin": "*", "access-control-allow-headers": "authorization, content-type", "access-control-allow-methods": "GET, POST, PUT, DELETE" };
    if (request.method() === "OPTIONS") return route.fulfill({ status: 204, headers });
    asked.push(`${request.method()} ${pathname}`);
    if (!online) return route.abort("internetdisconnected");
    if (pathname === "/v1/feed") await holding;
    const json = {
      "/v1/pals": { pals: [{ ...maya, since: ago(3 * 1440 + 60) }, { ...felix, since: ago(40 * 1440) }] },
      "/v1/feed": searchParams.get("before")?.endsWith("_b") ? { items: older, nextBefore: null } : { items: first, nextBefore: `${ago(130)}_b` },
      "/v1/bowl": { mine: [], pals: {} },
    }[pathname] ?? {};
    await route.fulfill({ headers, json });
  });
  await page.addInitScript(keep, { settings: { "poopalz.account": { $bytes: bytes(JSON.stringify(sam)) }, "poopalz.onboarded": true }, keys: { "api-token": bytes("made-up") } });
  await page.clock.install({ time: now });

  let go;
  holding = new Promise((done) => (go = done));
  await page.goto("/toilet");
  await see("Getting the newest drops…");
  if (await page.getByText("All quiet in here").count()) throw new Error("It said it was quiet before it knew");
  await picture("first-look");
  go();
  await see("“Never trust the green salsa.”");
  if (await page.getByText("Open a window. Open them all.").count()) throw new Error("It showed somebody signed in a made-up drop");
  await picture();
  await page.getByRole("button", { name: "Show older" }).click();
  await see("You and Maya");
  await picture("older");

  const reached = async (request) => {
    for (let tries = 0; !asked.includes(request); tries++) {
      if (tries > 100) throw new Error(`${request} never reached our server`);
      await new Promise((done) => setTimeout(done, 50));
    }
  };
  // Our server gets this phone's half of a new key, made in the browser.
  await reached("PUT /v1/bowl/key");

  const react = page.getByRole("button", { name: "React 🙌" }).first();
  await react.click();
  await see("🙌 You");
  await page.getByRole("button", { name: "Take back 🙌" }).click();
  await reached("DELETE /v1/drops/a/reactions");
  online = false;
  await react.click();
  await see("Couldn’t send that reaction");
  await picture("failed");
  await page.evaluate(() => document.dispatchEvent(new Event("visibilitychange")));
  await see("You’re offline");
  await see("“Never trust the green salsa.”");
  await picture("offline");
  online = true;
  await page.getByRole("button", { name: "Try again" }).click();
  await page.getByText("You’re offline", { exact: true }).waitFor({ state: "hidden" });

  await page.getByRole("button", { name: "Barge in on Maya" }).click();
  await page.getByRole("heading", { name: "Maya's loo" }).waitFor();
  // The browser says so of each that didn't get through.
  wrong.splice(0, wrong.length, ...wrong.filter((line) => !line.includes("ERR_INTERNET_DISCONNECTED")));
}
