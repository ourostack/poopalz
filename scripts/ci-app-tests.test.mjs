import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import test from "node:test";

// The app job's Test step from ci.yml, run with a stand-in for Xcode. Like the real one with -quiet, it says why a test
// failed only in the result bundle.
const step = readFileSync(new URL("../.github/workflows/ci.yml", import.meta.url), "utf8")
  .match(/- name: Test\n {8}run: \|\n((?: {10}.*\n|\n)+)/)[1].replace(/^ {10}/gm, "");
const xcode = `
xcodebuild() { echo "$*" >> runs; mkdir -p build/Test.xcresult; [ "$(wc -l < runs)" -gt 1 ]; }
xcrun() { case "$*" in *"test-results summary"*) cat summary.json;; *"test-results tests"*) cat tests.json;; esac; }
export -f xcrun
`;

/** Fails the first run for these reasons and passes any later one. */
function run(...reasons) {
  const cwd = mkdtempSync(path.join(tmpdir(), "app-tests-"));
  writeFileSync(path.join(cwd, "summary.json"), JSON.stringify({
    testFailures: reasons.map((failureText) => ({ failureText, targetName: "PoopalzUITests", testIdentifierString: "DuoUITests/testAddAPalCoversNothing()" })),
  }));
  writeFileSync(path.join(cwd, "tests.json"), JSON.stringify({
    testNodes: [{ nodeType: "UI test bundle", name: "PoopalzUITests", result: "Failed", children: [
      { nodeType: "Test Case", name: "testAddAPalCoversNothing()", nodeIdentifier: "DuoUITests/testAddAPalCoversNothing()", result: "Failed", children: reasons.map((reason) => ({ nodeType: "Failure Message", name: `DuoUITests.swift:42: ${reason}`, result: "Failed" })) },
      { nodeType: "Test Case", name: "testFine()", nodeIdentifier: "DuoUITests/testFine()", result: "Passed" },
    ] }, { nodeType: "Unit test bundle", name: "PoopalzTests", result: "Passed", children: [
      { nodeType: "Test Case", name: "quick()", nodeIdentifier: "ClockTests/quick()", result: "Passed" },
    ] }],
  }));
  const { status, stdout, stderr } = spawnSync("bash", ["-c", xcode + step], { cwd, encoding: "utf8", env: { ...process.env, RUNNER_TEMP: cwd, UDID: "a-phone" } });
  const asked = readFileSync(path.join(cwd, "runs"), "utf8").trim().split("\n");
  return { passed: status === 0, runs: asked.length, skipped: asked.map((args) => args.match(/-skip-testing:\S+/g) ?? []), said: stdout + stderr };
}

const machine = "Failed to get screenshot: Timed out while requesting screenshot.";

test("the app tests get one more go when only the simulator failed", () => {
  const { passed, runs, said } = run(machine);
  assert.deepEqual({ passed, runs }, { passed: true, runs: 2 }, said);
});

test("that go leaves out the UI tests that passed, which take over an hour", () => {
  assert.deepEqual(run(machine).skipped, [[], ["-skip-testing:PoopalzUITests/DuoUITests/testFine"]]);
});

test("a test that failed is never run again, even beside a simulator that did", () => {
  for (const reasons of [["Expectation failed: 1 == 2"], ["Expectation failed: 1 == 2", machine]]) {
    const { passed, runs, said } = run(...reasons);
    assert.deepEqual({ passed, runs }, { passed: false, runs: 1 }, said);
  }
});

test("the log says which line failed, and why", () => {
  const { said } = run("Expectation failed: 1 == 2");
  assert.match(said, /testAddAPalCoversNothing\(\) DuoUITests\.swift:42: Expectation failed: 1 == 2/);
  assert.doesNotMatch(said, /testFine/);
});
