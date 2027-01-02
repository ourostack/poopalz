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

function write(files) {
  const made = mkdtempSync(join(tmpdir(), "part-"));
  try {
    for (const [file, words] of Object.entries(files)) writeFileSync(join(made, file), words);
    return presses(made).map(name);
  } finally {
    rmSync(made, { recursive: true });
  }
}

test("a test on one line doesn't hide the next, and a file of helpers has none", () => {
  const wheel = "  func testStandingStill() {\n  }\n";
  const two = "  func testOne() { one() }\n  @MainActor func testTwo() async throws\n  {\n  }\n";
  assert.deepEqual(write({ "WheelTests.swift": wheel, "TwoTests.swift": two, "Help.swift": "func wait() {\n}\n" }), [
    "light TwoTests/testOne", "dark TwoTests/testOne", "light TwoTests/testTwo", "dark TwoTests/testTwo", "still-light WheelTests/testStandingStill",
  ]);
});

test("it stops when the one for Reduce Motion has gone", () => {
  assert.throws(() => write({ "WheelTests.swift": "  func testStill() {\n  }\n" }), /testStandingStill is gone/);
});
