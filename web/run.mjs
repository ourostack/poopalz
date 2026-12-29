import { chromium, firefox, webkit } from "playwright"; import { createServer } from "node:http"; import { readFile } from "node:fs/promises";
const types = { html: "text/html", js: "text/javascript", wasm: "application/wasm", json: "application/json" };
const page = `<script type="module">
import { WASI, File, OpenFile, ConsoleStdout } from "/shim/index.js";
const lines = []; const out = () => ConsoleStdout.lineBuffered((l) => lines.push(l));
const load = async (f) => { const t = performance.now(); const wasi = new WASI(["x"], [], [new OpenFile(new File([])), out(), out()]); const m = await WebAssembly.compileStreaming(fetch(f)); const i = await WebAssembly.instantiate(m, { wasi_snapshot_preview1: wasi.wasiImport }); return { wasi, i, ms: performance.now() - t }; };
const open = async () => { const { wasi, i, ms } = await load("/DoorWeb.wasm"); wasi.initialize(i); const x = i.exports;
  return { ms, on: (s) => { const b = new TextEncoder().encode(s); const p = x.brain_room(b.length || 1); new Uint8Array(x.memory.buffer, p, b.length).set(b); const n = x.brain_on(b.length); return new TextDecoder().decode(new Uint8Array(x.memory.buffer, x.brain_reply(), n)); } }; };
const script = await (await fetch("/script.json")).json();
for (const tries of [1, 2, 3]) {
  let at = "opening", wrong = 0;
  try { const { on, ms } = await open(); for (const [line, want] of script) { at = line; const got = on(line); if (got !== want) { wrong++; lines.push("wrong: " + line + " gave " + got + " and not " + want); } }
    lines.push("DOOR " + (script.length - wrong) + " of " + script.length + " right, ready in " + ms.toFixed(0) + " ms"); }
  catch (e) { lines.push("DOOR threw at '" + at + "': " + e.name + ": " + e.message); }
}
for (const how of ["many", "group"]) for (const n of [10, 50, 100, 200, 400, 700, 1000, 3000, 10000]) { try { const { on } = await open(); lines.push("COUNT " + how + " " + n + " " + on(how + " " + n)); } catch (e) { lines.push("COUNT " + how + " " + n + " threw " + e.name + ": " + e.message); } }
try { const { on } = await open(); on("listen"); for (let k = 0; k < 20000; k++) on("say x"); lines.push("COUNT 20000 messages one after another, last " + on("say y")); } catch (e) { lines.push("COUNT messages threw " + e.message); }
try { const { wasi, i, ms } = await load("/Speed.wasm"); lines.push("speed ready in " + ms.toFixed(0) + " ms"); wasi.start(i); } catch (e) { lines.push("speed threw " + e.stack); }
window.done = lines;
</script>`;
const server = createServer(async (q, r) => { try { const f = q.url === "/" ? null : q.url.startsWith("/shim/") ? "node_modules/@bjorn3/browser_wasi_shim/dist/" + q.url.slice(6) : q.url.slice(1); r.setHeader("content-type", types[f ? f.split(".").pop() : "html"]); r.end(f ? await readFile(f) : page); } catch { r.statusCode = 404; r.end(); } }).listen(8123);
let bad = 0;
for (const b of [chromium, firefox, webkit]) { const it = await b.launch(); const p = await it.newPage(); p.on("pageerror", (e) => console.log("page error", e.message)); await p.goto("http://localhost:8123/"); const lines = await p.waitForFunction(() => window.done, null, { timeout: 120000 }).then((h) => h.jsonValue(), (e) => ["DOOR never finished: " + e.message]); for (const l of lines) console.log("BROWSER", b.name(), it.version(), l); if (!lines.some((l) => /DOOR (\d+) of \1 right/.test(l))) bad++; await it.close(); }
server.close(); process.exit(bad ? 1 : 0);
