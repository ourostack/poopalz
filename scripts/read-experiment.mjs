// How an experiment went, from totals that never say who.
//
//   node scripts/read-experiment.mjs pooping-lines
//
// Needs CLOUDFLARE_API_TOKEN with read access to the database, and `npm ci` in api/. It says nothing about which version is
// better until the experiment is over: a look halfway picks a winner by luck far too often.
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { fileURLToPath, pathToFileURL } from "node:url";

const api = new URL("../api/", import.meta.url);
const { read } = await import(pathToFileURL(createRequire(new URL("package.json", api)).resolve("app-services")).href);
const name = process.argv[2];
if (!/^[a-z-]+$/.test(name ?? "")) throw new Error("Say which: node scripts/read-experiment.mjs pooping-lines");
const experiment = JSON.parse(readFileSync(new URL(`experiments/${name}.json`, api), "utf8"));
const ran = spawnSync("npx", ["wrangler", "d1", "execute", "poopalz", "--remote", "--json", "--command",
  `SELECT name, SUM(count) AS count FROM event_counts WHERE name LIKE 'try.${name}.%' AND day BETWEEN '${experiment.from}' AND '${experiment.to}' GROUP BY name`], {
  cwd: fileURLToPath(api), encoding: "utf8", env: { ...process.env, CI: "1" },
});
if (ran.status !== 0) throw new Error(`Couldn't read the database.\n${ran.stdout}${ran.stderr}`);
const counts = Object.fromEntries(JSON.parse(ran.stdout)[0].results.map((row) => [row.name, row.count]));
const base = experiment.versions.find((v) => v.name === experiment.compareWith);
const { over, kinds, versions } = read(experiment, counts, new Date().toISOString().slice(0, 10));
console.log(`${experiment.question}\nGuess: ${experiment.guess}\n${over ? `Over since ${experiment.to}.` : `Runs until ${experiment.to}. Too early to say anything.`}`);
for (const [title, rows] of [["By kind", kinds], ["By version", versions]]) {
  if (!rows.length) continue;
  console.log(`\n${title.padEnd(20)}${experiment.shown.padStart(8)}${experiment.decides.padStart(8)}`);
  for (const row of rows) {
    const words = !over ? "" : (row.name === base.name || row.name === base.kind) && row.verdict !== "worse" ? "what the rest are compared with" : row.guard ? `worse: ${row.guard}` : row.verdict;
    console.log(`${row.name.padEnd(20)}${String(row.shown).padStart(8)}${String(row.decided).padStart(8)}   ${words}`);
  }
}
