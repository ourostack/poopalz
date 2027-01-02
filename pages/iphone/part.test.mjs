// Every press is in one part, and no part has much more to do than another. Run with: node --test pages/iphone/part.test.mjs
import assert from "node:assert/strict";
import { mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { count, deal, presses, runs } from "./part.mjs";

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

test("what Xcode is given is every press once, and only shares an install where iOS asks nothing", () => {
  const lines = deal(all, count(all)).flatMap((part) => runs(part.presses)).map((line) => line.split(" "));
  assert.deepEqual(lines.flatMap(([look, ...tests]) => tests.map((test) => `${look} ${test}`)).sort(), all.map(name).sort());
  for (const asks of ["WheelTests/testDroppingOne", "FirstRunTests/testYouBringAPal", "PoopingAskTests/testItShowsOneAndEndsFirstRun"])
    for (const look of ["light", "dark"]) assert.ok(lines.some((line) => line.join(" ") === `${look} ${asks}`), `${look} ${asks} isn't alone`);
});

test("a file whose app doesn't start fresh gets an install for each test", () => {
  const made = write({ "WheelTests.swift": "  func testStandingStill() {\n  }\n", "OldTests.swift": "  let app = XCUIApplication()\n  func testA() {\n  }\n",
    "NewTests.swift": "  let app = XCUIApplication.fresh()\n  func testB() {\n  }\n  func testC() {\n  }\n" }, (all) => runs(all));
  assert.deepEqual(made.filter((line) => line.startsWith("light")), ["light NewTests/testB NewTests/testC", "light OldTests/testA"]);
});

test("a function inside a test counts as the test's", () => {
  const inside = "  func testOne() {\n    func at() {\n      one()\n    }\n    two()\n    three()\n  }\n  func see() {\n  }\n";
  const [one] = write({ "WheelTests.swift": "  func testStandingStill() {\n  }\n", "OneTests.swift": inside }, (all) => all);
  assert.equal(one.seconds, 8 + 1.5 * 4);
});

test("more pages get more parts", () => assert.ok(count([...all, ...all]) > count(all)));

function write(files, use = (all) => all.map(name)) {
  const made = mkdtempSync(join(tmpdir(), "part-"));
  try {
    for (const [file, words] of Object.entries(files)) writeFileSync(join(made, file), words);
    return use(presses(made));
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
