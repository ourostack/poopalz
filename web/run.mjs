import { chromium, firefox, webkit } from "playwright"; import { createServer } from "node:http"; import { readFile } from "node:fs/promises";
const types = { html: "text/html", js: "text/javascript", wasm: "application/wasm", json: "application/json" };
const page = `<script>window.go = (file, what) => new Promise((done) => { const lines = [], w = new Worker("/worker.js", { type: "module" }); w.onerror = (e) => { lines.push("worker error " + e.message); done(lines); }; w.onmessage = ({ data }) => { if (data === null) { w.terminate(); done(lines); } else lines.push(data); }; w.postMessage([file, what]); })</script>`;
const server = createServer(async (q, r) => { try { const f = q.url === "/" ? null : q.url.startsWith("/shim/") ? "node_modules/@bjorn3/browser_wasi_shim/dist/" + q.url.slice(6) : q.url.slice(1); r.setHeader("content-type", types[f ? f.split(".").pop() : "html"]); r.end(f ? await readFile(f) : page); } catch { r.statusCode = 404; r.end(); } }).listen(8123);
const within = (ms, p) => Promise.race([p, new Promise((_, no) => setTimeout(() => no(new Error("hung for " + ms / 1000 + " s")), ms))]);
for (const kind of [chromium, firefox, webkit]) {
  let it = await kind.launch();
  const go = async (file, what) => {
    let lines;
    try { const p = await it.newPage(); await p.goto("http://localhost:8123/"); lines = await within(what === "speed" ? 180000 : 30000, p.evaluate(([f, w]) => window.go(f, w), [file, what])); await within(5000, p.close()); }
    catch (e) { lines = [...(lines ?? []), "COUNT " + what + " " + e.message.split("\n")[0]]; within(3000, it.close()).catch(() => {}); it = await kind.launch(); }
    for (const l of lines) console.log("BROWSER", kind.name(), it.version(), file.slice(1, -5), l);
    return lines.join("\n");
  };
  for (const file of ["/DoorWeb.wasm", "/DoorBig.wasm"]) {
    await go(file, "door"); await go(file, "door"); await go(file, "talk");
    for (const how of ["many", "group"]) for (const n of [100, 200, 400, 700, 1000, 2000, 4000]) if (!/sum/.test(await go(file, how + " " + n))) break;
  }
  await go("/Speed.wasm", "speed");
  within(3000, it.close()).catch(() => {});
}
process.exit(0);
