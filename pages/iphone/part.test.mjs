// Every press is in one part, and no part has much more to do than another. Run with: node --test pages/iphone/part.test.mjs
import assert from "node:assert/strict";
import { mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { count, deal, presses } from "./part.mjs";

const folder = new URL("Tests/", import.meta.url).pathname;
const all = presses(folder);
const name = ({ look, test }) => `${look} ${test}`;

test("each test in Tests is pressed in light and dark, and the one for Reduce Motion once", () => {
  const written = readdirSync(folder).flatMap((file) =>
    [...readFileSync(join(folder, file), "utf8").matchAll(/func (test\w*)/g)].map(([, test]) => `${file.slice(0, -6)}/${test}`));
  const still = "WheelTests/testStandingStill";
  const wanted = written.flatMap((test) => (test === still ? [`still-light ${test}`] : [`light ${test}`, `dark ${test}`]));
  assert.deepEqual(all.map(name).sort(), wanted.sort());
});

test("however many parts there are, each press is in exactly one", () => {
  for (const parts of [1, 2, count(all), 9]) assert.deepEqual(deal(all, parts).flatMap((part) => part.presses.map(name)).sort(), all.map(name).sort());
});

test("no part has more to do than another by more than its longest press", () => {
  const seconds = deal(all, count(all)).map((part) => part.seconds);
  assert.ok(Math.max(...seconds) - Math.min(...seconds) <= Math.max(...all.map((press) => press.seconds)), `${seconds}`);
});

test("more pages get more parts", () => assert.ok(count([...all, ...all]) > count(all)));

test("a file without a test stops it", () => {
  const empty = mkdtempSync(join(tmpdir(), "part-"));
  try {
    writeFileSync(join(empty, "NoneTests.swift"), "final class NoneTests: XCTestCase {\n}\n");
    assert.throws(() => presses(empty), /NoneTests.swift has no tests/);
  } finally {
    rmSync(empty, { recursive: true });
  }
});
