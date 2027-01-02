// The pages are pressed again when a file they borrow from today's app changes. Run with: node --test pages/changed.test.mjs
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { copyFileSync, mkdirSync, mkdtempSync, renameSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, test } from "node:test";

const root = mkdtempSync(join(tmpdir(), "changed-"));
after(() => rmSync(root, { recursive: true }));
const git = (...words) => execFileSync("git", ["-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false", ...words], { cwd: root });
const commit = () => (git("add", "-A"), git("commit", "-qm", "A change"));
const changed = (since = "HEAD^1") => execFileSync(process.execPath, [join(root, "pages/changed.mjs"), since], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }).trim();

git("init", "-q");
for (const folder of ["pages/iphone/Sources/today", "Poopalz/Design"]) mkdirSync(join(root, folder), { recursive: true });
copyFileSync(new URL("changed.mjs", import.meta.url), join(root, "pages/changed.mjs"));
for (const name of ["Palette", "Other"]) writeFileSync(join(root, `Poopalz/Design/${name}.swift`), "");
symlinkSync("../../../../Poopalz/Design/Palette.swift", join(root, "pages/iphone/Sources/today/Palette.swift"));
commit();

test("a file of today's app that no page borrows is a no", () => {
  writeFileSync(join(root, "Poopalz/Design/Other.swift"), "// new");
  commit();
  assert.equal(changed(), "no");
});

test("a borrowed file is a yes, also when it's moved away from its link", () => {
  writeFileSync(join(root, "Poopalz/Design/Palette.swift"), "// new");
  commit();
  assert.equal(changed(), "yes");
  renameSync(join(root, "Poopalz/Design/Palette.swift"), join(root, "Poopalz/Design/Colours.swift"));
  commit();
  assert.equal(changed(), "yes");
});

test("a commit that isn't here is a yes", () => assert.equal(changed("0".repeat(40)), "yes"));
