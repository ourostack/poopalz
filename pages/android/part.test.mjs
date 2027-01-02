// Every press is in one part, and more pages get more parts. Run with: node --test pages/android/part.test.mjs
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { count, deal, presses } from "./part.mjs";

const say = (what) => execFileSync(process.execPath, [fileURLToPath(new URL("part.mjs", import.meta.url)), what], { encoding: "utf8", stdio: "pipe" }).trim();
const java = fileURLToPath(new URL("press/src/main/java", import.meta.url));
const all = presses(java);

test("the parts GitHub starts press every class with a test in it, each once", () => {
  const written = execFileSync("grep", ["-rl", "org.junit.Test;", java], { encoding: "utf8" }).trim().split("\n")
    .map((file) => file.slice(java.length + 1, -".java".length).replaceAll("/", "."));
  const parts = JSON.parse(say("count"));
  assert.deepEqual(parts.flatMap((part) => say(`${part}/${parts.length}`).split(",")).sort(), written.sort());
});

test("no part has more to do than another by more than its longest press", () => {
  const seconds = deal(all, count(all)).map((part) => part.seconds);
  assert.ok(Math.max(...seconds) - Math.min(...seconds) <= Math.max(...all.map((press) => press.seconds)), `${seconds}`);
});

test("more pages get more parts", () => assert.ok(count([...all, ...all]) > count(all)));

test("a press is found by the test in it, not by its file's name, and a helper isn't one", () => {
  const made = mkdtempSync(join(tmpdir(), "part-"));
  try {
    mkdirSync(join(made, "com/app"), { recursive: true });
    writeFileSync(join(made, "com/app/Odd.java"), "@Test\npublic void one() {}");
    writeFileSync(join(made, "com/app/Help.java"), "final class Help {}");
    assert.deepEqual(presses(made).map(({ name }) => name), ["com.app.Odd"]);
  } finally {
    rmSync(made, { recursive: true });
  }
});

test("a part with nothing in it is refused, because Android would press everything", () => {
  for (const part of ["0/3", "4/3", `1/${all.length + 1}`, ""]) assert.throws(() => say(part));
});
