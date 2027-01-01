// Words we don't use and claims that aren't true, anywhere someone reads them. The Ouro check only opens the sites, so this also reads the app, the
// API's pushes and emails, and the App Store listing.
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";

const root = new URL("../../../", import.meta.url);
/** People are pals and the app is Poopalz. Nobody is a "poop pal", and "to poopal" isn't a verb. */
const NOT_OURS = /\bpoo(p[- ]?)?pal(s|ed|ing)?\b/i;
/** The log is backed up to our server, locked, unless you turn that off. Say who can open it, not that it stays put. */
const NOT_TRUE = /(\bnever|\bnot|n['’]t) leaves? (this|your|the) (i?phone|device)\b|\blog (stays|lives|is|is kept) (only )?on (your|the) i?phone\b/i;
/** You can pick a pal to see a detail, and we do store more than the kind of a drop. Say who can read it: not us. */
const TOO_MUCH = /\bnever shared\b|\bpals never see (it|your private)\b|\bonly you (can )?see\b|\bonly the kind of poo\b|\bonly part of a drop\b|\bonly your phones can\b|\bpals don['’]t see it\b|\bjust for you\b|\bonly the emoji\b/i;

for (const [name, wrong] of [["nobody is called a poop pal", NOT_OURS], ["nothing says the private log stays on the phone", NOT_TRUE], ["nothing promises more privacy than there is", TOO_MUCH]]) test(name, () => {
  const files = execFileSync("git", ["ls-files", "Poopalz", "PoopalzWidgets", "Packages", "api/src", "sites", "distribution"], { cwd: root, encoding: "utf8" })
    .split("\n").filter((file) => /\.(swift|js|ts|tsx|astro|html|json)$/.test(file) && !file.includes("/test/"));
  for (const part of ["Poopalz/", "api/src/", "sites/com/src/", "sites/com/public/", "sites/com/src/pages/", "sites/org/src/pages/", "sites/shared/layouts/", "distribution/app-store.json"]) {
    assert.ok(files.some((file) => file.startsWith(part)), `${part} should be read`);
  }
  const found = files.flatMap((file) => readFileSync(new URL(file, root), "utf8").split("\n").flatMap((line, i) => (wrong.test(line) ? [`${file}:${i + 1} ${line.trim()}`] : [])));
  assert.deepEqual(found, []);
});

test("what strangers see is written once, and every page that says so takes it from there", () => {
  const pages = execFileSync("git", ["ls-files", "sites/*.astro"], { cwd: root, encoding: "utf8" }).split("\n").filter(Boolean).map((file) => [file, readFileSync(new URL(file, root), "utf8")]);
  const takes = pages.filter(([, page]) => page.includes('from "@/strangers"'));
  assert.deepEqual(takes.map(([file]) => file.replace(/^sites\/(\w+)\/src\/pages\/(.+)\.astro$/, "$1 $2")).sort(), ["com index", "com p", "org health-privacy", "org privacy"]);
  for (const [file, page] of takes) {
    assert.ok(page.includes("{strangersCant}"), `${file} says what strangers can't see`);
    assert.ok(page.includes("{strangersCan}") || page.includes("https://poopalz.org/privacy#strangers"), `${file} says what strangers can see, or links to it`);
  }
  assert.deepEqual(pages.filter(([, page]) => /come and go|which pal you know/.test(page)).map(([file]) => file), []);
  // The App Store listing can't take it from there, so it has to say the same words.
  const listing = readFileSync(new URL("distribution/app-store.json", root), "utf8");
  const [, cant, can] = /strangersCant = "(.+)";\nexport const strangersCan = "(.+)";/.exec(readFileSync(new URL("sites/shared/strangers.ts", root), "utf8"));
  for (const words of [`Strangers in the loo don't get ${cant}.`, `They can see ${can},`]) assert.ok(listing.includes(words), `the App Store listing says: ${words}`);
});

test("what needs medical help right away is written once, and every page that lists the cancer signs says it", () => {
  const pages = execFileSync("git", ["ls-files", "sites/*.astro"], { cwd: root, encoding: "utf8" }).split("\n").filter(Boolean).map((file) => [file, readFileSync(new URL(file, root), "utf8")]);
  const signs = pages.filter(([, page]) => page.includes("Losing weight without trying"));
  assert.ok(signs.length >= 2, "the home page and the checkup page list them");
  for (const [file, page] of signs) for (const words of ["{helpNow}", "{call911}"]) assert.ok(page.includes(words), `${file} says ${words}`);
  const own = /coffee grounds|signs of shock|medical help right away(?!<\/strong> if you have \{helpNow\})|call 911(?! or your local emergency number if \{call911\})/i;
  assert.deepEqual(pages.filter(([, page]) => own.test(page)).map(([file]) => file), []);
});
