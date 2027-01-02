import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import test from "node:test";

// The step in the-toilet.yml that decides, run with a stand-in for gh that hands the pull request to the step's own filter.
const step = readFileSync(new URL("../../.github/workflows/the-toilet.yml", import.meta.url), "utf8")
  .match(/- id: ask\n[^]*? {8}run: \|\n((?: {10}.*\n|\n)+)/)[1].replace(/^ {10}/gm, "");
const gh = `gh() { [ -n "$ANSWER" ] && [ "$2 $3" = "repos/o/r/pulls/7 --jq" ] && jq "$4" <<<"$ANSWER"; }\n`;

/** What it writes for the jobs after it. */
function asks(pull) {
  const cwd = mkdtempSync(path.join(tmpdir(), "before-merge-"));
  const out = path.join(cwd, "out");
  const { status, stderr } = spawnSync("bash", ["-e", "-c", `: > "$GITHUB_OUTPUT"\n${gh}${step}`], { encoding: "utf8", env: {
    ...process.env, GITHUB_REPOSITORY: "o/r", PULL: "7", GITHUB_OUTPUT: out, GITHUB_STEP_SUMMARY: path.join(cwd, "said"), ANSWER: pull ? JSON.stringify(pull) : "",
  } });
  assert.equal(status, 0, stderr);
  return readFileSync(out, "utf8");
}

test("a pull request that merges itself, or has merged, leaves the iPhone to main", () => {
  assert.equal(asks({ merged: false, auto_merge: { merge_method: "squash" } }), "press=no\n");
  assert.equal(asks({ merged: true, auto_merge: null }), "press=no\n");
});

test("one that's held gets its iPhone pressed, and so does one GitHub can't answer for", () => {
  assert.equal(asks({ merged: false, auto_merge: null }), "");
  assert.equal(asks(undefined), "");
});
