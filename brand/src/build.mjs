// Writes brand/*.svg from the pal drawings. Run: node brand/src/build.mjs
import { writeFileSync, mkdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import * as P from "./pals.mjs";

const out = join(dirname(fileURLToPath(import.meta.url)), "..");
const files = {
  "pals/PalWave.svg": P.palWave(),
  "pals/PalsHighFive.svg": P.palsHighFive(),
  "pals/PalSleepy.svg": P.palSleepy(),
  "pals/PalCheer.svg": P.palCheer(),
};
for (const [name, body] of Object.entries(files)) {
  mkdirSync(dirname(join(out, name)), { recursive: true });
  writeFileSync(join(out, name), body);
  console.log("wrote", name);
}

const { wordmarkSvg } = await import("./wordmark.mjs");
writeFileSync(join(out, "wordmark/poopalz-wordmark.svg"), (mkdirSync(join(out, "wordmark"), { recursive: true }), wordmarkSvg()));
writeFileSync(join(out, "wordmark/poopalz-wordmark-cream.svg"), wordmarkSvg({ ink: P.C.cream }));
console.log("wrote wordmark");
mkdirSync(join(out, "app-icon"), { recursive: true });
writeFileSync(join(out, "app-icon/AppIcon.svg"), P.appIcon());
console.log("wrote app-icon");
