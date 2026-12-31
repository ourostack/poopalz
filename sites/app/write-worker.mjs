// Writes sw.js into a finished build, from worker.js and the build's own files. `node write-worker.mjs [folder]`
import { createHash } from "node:crypto";
import { readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const folder = process.argv[2] ?? "dist";
const worker = readFileSync(new URL("worker.js", import.meta.url), "utf8");
const hash = (what, as) => createHash("sha256").update(what).digest(as);

const files = {};
for (const name of readdirSync(folder, { recursive: true }).sort()) {
  if (["_headers", "_redirects", "sw.js", "version.txt"].includes(name) || statSync(join(folder, name)).isDirectory()) continue;
  files[name === "index.html" ? "/signin" : `/${name}`] = hash(readFileSync(join(folder, name)), "base64");
}
// The worker sends people where Cloudflare would.
const redirects = Object.fromEntries(readFileSync(join(folder, "_redirects"), "utf8").split("\n")
  .map((line) => line.trim().split(/\s+/)).filter(([from, to]) => to && !from.startsWith("#")));

// The page's rules are kept with it, so a change to them is a new version too.
const rules = readFileSync(join(folder, "_headers"));
const lists = `const FILES = ${JSON.stringify(files, null, 2)};\nconst REDIRECTS = ${JSON.stringify(redirects)};\n`;
writeFileSync(join(folder, "sw.js"), `${lists}const VERSION = "${hash(lists + worker + rules, "hex").slice(0, 16)}";\n${worker}`);
