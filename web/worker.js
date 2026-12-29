// Runs one try off the page's own thread, as the app will.
import { WASI, File, OpenFile, ConsoleStdout } from "/shim/index.js";
const say = (l) => postMessage(l), out = () => ConsoleStdout.lineBuffered(say);
const load = async (f) => { const t = performance.now(); const wasi = new WASI(["x"], [], [new OpenFile(new File([])), out(), out()]); const m = await WebAssembly.compileStreaming(fetch(f)); const i = await WebAssembly.instantiate(m, { wasi_snapshot_preview1: wasi.wasiImport }); return { wasi, i, ms: performance.now() - t }; };
const open = async (f) => { const { wasi, i, ms } = await load(f); wasi.initialize(i); const x = i.exports;
  return { ms, on: (s) => { const b = new TextEncoder().encode(s); const p = x.brain_room(b.length || 1); new Uint8Array(x.memory.buffer, p, b.length).set(b); const n = x.brain_on(b.length); return new TextDecoder().decode(new Uint8Array(x.memory.buffer, x.brain_reply(), n)); } }; };
onmessage = async ({ data: [file, what] }) => {
  let at = "opening";
  try {
    if (what.startsWith("speed")) { const { wasi, i, ms } = await load(file); say("speed ready in " + ms.toFixed(0) + " ms"); if (what === "speed after 30 s") await new Promise((r) => setTimeout(r, 30000)); wasi.start(i); }
    else {
      const { on, ms } = await open(file);
      if (what === "door") { let right = 0; const script = await (await fetch("/script.json")).json(); for (const [line, want] of script) { at = line; const got = on(line); if (got === want) right++; else say("wrong: " + line + " gave " + got + " and not " + want); } say("DOOR " + right + " of " + script.length + " right, ready in " + ms.toFixed(0) + " ms"); }
      else if (what === "talk") { on("listen"); for (let k = 0; k < 20000; k++) on("say x"); say("COUNT 20000 messages one after another, last " + on("say y")); }
      else { at = what; say("COUNT " + what + " " + on(what)); }
    }
  } catch (e) { say("threw at '" + at + "': " + e.name + ": " + e.message); }
  postMessage(null);
};
