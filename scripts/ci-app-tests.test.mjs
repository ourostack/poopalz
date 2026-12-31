import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import test from "node:test";

// The app job's Test step from ci.yml, run with a stand-in for Xcode. Like the real one with -quiet, it says why a test
// failed only in the result bundle. The step runs the tests in two halves at once; here the second one is what fails.
const step = readFileSync(new URL("../.github/workflows/ci.yml", import.meta.url), "utf8")
  .match(/- name: Test\n {8}run: \|\n((?: {10}.*\n|\n)+)/)[1].replace(/^ {10}/gm, "");
const xcode = `
xcodebuild() {
  case "$*" in
    *id=a-phone*-only-testing:PoopalzUITests/FirstDropUITests*) echo >> first; mkdir -p build/first-drop.xcresult;;
    *id=another*-skip-testing:PoopalzUITests/FirstDropUITests*) 
      echo >> runs; [ "$(wc -l < runs)" -gt "\${DIES:-0}" ] || { echo "$SAYS"; return 1; }
      mkdir -p build/the-rest.xcresult; [ "$(wc -l < runs)" -gt 1 ];;
    *) echo "unexpected: $*"; return 1;;
  esac
}
xcrun() {
  case "$*" in *"--path build/the-rest.xcresult"*) [ -d build/the-rest.xcresult ] || return 1;; esac
  case "$*" in
    *"test-results summary"*) cat summary.json;; *"test-results tests"*) cat tests.json;;
    "xcresulttool merge build/first-drop.xcresult build/the-rest.xcresult --output-path build/Test.xcresult")
      echo >> merges; [ -d build/the-rest.xcresult ] && mkdir build/Test.xcresult;;
  esac
}
export -f xcrun
`;

/** Fails the first run for these reasons and passes any later one. */
const run = (...reasons) => go(reasons);

/** env: DIES is how many runs end before saving any results, and SAYS is what they leave in the log. */
function go(reasons, env = {}) {
  const cwd = mkdtempSync(path.join(tmpdir(), "app-tests-"));
  writeFileSync(path.join(cwd, "summary.json"), JSON.stringify({
    testFailures: reasons.map((failureText) => ({ failureText, targetName: "PoopalzUITests", testIdentifierString: "DuoUITests/testAddAPalCoversNothing()" })),
  }));
  writeFileSync(path.join(cwd, "tests.json"), JSON.stringify({
    testNodes: [{ nodeType: "Test Suite", name: "DuoUITests", result: "Failed", children: [
      { nodeType: "Test Case", name: "testAddAPalCoversNothing()", result: "Failed", children: reasons.map((reason) => ({ nodeType: "Failure Message", name: `DuoUITests.swift:42: ${reason}`, result: "Failed" })) },
      { nodeType: "Test Case", name: "testFine()", result: "Passed" },
    ] }],
  }));
  const { status, stdout, stderr } = spawnSync("bash", ["-ec", xcode + step], { cwd, encoding: "utf8", env: { ...process.env, RUNNER_TEMP: cwd, SIM: "a-phone", SECOND: "another", SAYS: "", GITHUB_ENV: path.join(cwd, "env"), ...env } });
  const times = (what) => readFileSync(path.join(cwd, what), "utf8").length;
  assert.deepEqual([times("first"), times("merges")], [1, 1], "the half that passed runs once, and both halves' results are kept");
  return { passed: status === 0, runs: times("runs"), said: stdout + stderr, apart: existsSync(path.join(cwd, "env")) };
}

const machine = "Failed to get screenshot: Timed out while requesting screenshot.";

test("the app tests get one more go when only the simulator failed", () => {
  const { passed, runs, said } = run(machine);
  assert.deepEqual({ passed, runs }, { passed: true, runs: 2 }, said);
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

test("a half that saved no results gets one more go only when its log names the machine and no failed test", () => {
  const lost = "Lost connection to testmanagerd";
  for (const [env, passed, runs, apart] of [
    [{ DIES: "1", SAYS: lost }, true, 2, false],
    [{ DIES: "2", SAYS: lost }, false, 2, true],
    [{ DIES: "1", SAYS: "something else" }, false, 1, true],
    [{ DIES: "1", SAYS: `${lost}\nFailing tests:\n\tDuoUITests.testAddAPalCoversNothing()` }, false, 1, true],
  ]) {
    const was = go([], env);
    assert.deepEqual({ passed: was.passed, runs: was.runs, apart: was.apart }, { passed, runs, apart }, was.said);
  }
});
