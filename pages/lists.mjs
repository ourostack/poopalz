// Makes the lists of what only Poopalz has, from the files that are there, so that a page never edits a list another page edits
// too. pages/README.md says which files. Run it before a platform is built: node pages/lists.mjs web, android or iphone
//
// Git leaves out what it makes. A part with a description and no drawing on a platform doesn't build there.
import { existsSync, readdirSync, readFileSync, writeFileSync } from "node:fs";

const at = (path) => new URL(path, import.meta.url);
/** The names of a folder's files, without their ending. */
const names = (folder, ending) =>
  existsSync(at(folder)) ? readdirSync(at(folder)).filter((file) => file.endsWith(ending)).map((file) => file.slice(0, -ending.length)).sort() : [];
const write = (path, lines) => writeFileSync(at(path), `${lines.join("\n")}\n`);
const made = "// Made by pages/lists.mjs, so never edit it.";
const kotlin = "android/app/src/main/kotlin/com/poopalz/pages";

const parts = names("parts/", ".json").filter((name) => name.startsWith("App.")).map((name) => name.slice(4));

const platforms = {
  web() {
    const file = (name) => name.replace(/(?<!^)[A-Z]/g, "-$&").toLowerCase();
    const jobs = names("../sites/app/src/jobs/", ".ts").map((job) => [job, job.replace(/-(.)/g, (_, letter) => letter.toUpperCase())]);
    write("../sites/app/src/lists.ts", [
      made,
      'import type { PageJob } from "./brain";',
      ...parts.map((name) => `import { ${name} } from "./${file(name)}";`),
      ...jobs.map(([job, name]) => `import { ${name}Job } from "./jobs/${job}";`),
      "",
      `export const components = { ${parts.map((name) => `"App.${name}": ${name}`).join(", ")} };`,
      `export const jobs: Record<string, PageJob> = { ${jobs.map(([, name]) => `"App.${name[0].toUpperCase()}${name.slice(1)}": ${name}Job`).join(", ")} };`,
    ]);
  },
  android() {
    write(`${kotlin}/Lists.kt`, [
      made,
      "package com.poopalz.pages",
      "",
      "import bot.ouro.ui.app.OuroAppPart",
      "",
      "internal fun ownParts(shape: (String) -> Map<String, Any?>): Map<String, OuroAppPart> = mapOf(",
      ...parts.map((name) => `    "App.${name}" to OuroAppPart(shape("App.${name}")) { ${name}Part() },`),
      ")",
      "",
      "internal val ownJobs: Map<String, PageJob> = mapOf(",
      ...names(`${kotlin}/jobs/`, ".kt").map((name) => `    "App.${name}" to ${name},`),
      ")",
    ]);
  },
  iphone() {
    write("iphone/needs.json", [JSON.stringify({ include: names("iphone/needs/", ".yml").map((name) => `needs/${name}.yml`) })]);
    const list = (lines) => (lines.length ? ["[", ...lines.map((line) => `    ${line},`), "]"] : ["[:]"]).join("\n");
    write("iphone/Sources/Lists.swift", [
      made,
      "import OuroA2UI",
      "",
      `@MainActor let ownParts: [String: OuroScreenComponent] = ${list(parts.map((name) => `"App.${name}": OuroScreenComponent { ${name}Part(part: $0) }`))}`,
      "",
      `@MainActor let ownJobs: [String: any PageJob.Type] = ${list(names("iphone/Sources/jobs/", ".swift").map((name) => `"App.${name}": ${name}.self`))}`,
    ]);
  },
};

const platform = process.argv[2];
if (!Object.hasOwn(platforms, platform ?? "")) {
  console.error("Say web, android or iphone.");
  process.exit(2);
}
// Each part's description is a file of its own, and each platform reads them all as one.
write("parts/parts.json", [JSON.stringify(Object.fromEntries(parts.map((name) => [`App.${name}`, JSON.parse(readFileSync(at(`parts/App.${name}.json`), "utf8"))])), null, 2)]);
platforms[platform]();
