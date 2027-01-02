// A page's part and job are in every platform's lists because their files are there. Run with: node --test pages/lists.test.mjs
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { after, test } from "node:test";

const kotlin = "pages/android/app/src/main/kotlin/com/poopalz/pages";
const root = mkdtempSync(join(tmpdir(), "lists-"));
after(() => rmSync(root, { recursive: true }));

function put(path, words = "") {
  mkdirSync(dirname(join(root, path)), { recursive: true });
  writeFileSync(join(root, path), words);
}
function lists(platform, file) {
  execFileSync(process.execPath, [join(root, "pages/lists.mjs"), platform]);
  return readFileSync(join(root, file), "utf8");
}

for (const folder of ["pages/parts", "pages/iphone/Sources", kotlin, "sites/app/src"]) mkdirSync(join(root, folder), { recursive: true });
copyFileSync(new URL("lists.mjs", import.meta.url), join(root, "pages/lists.mjs"));
put("pages/parts/App.ReviewCards.json", '{ "description": "Cards" }');
put("pages/parts/App.Wheel.json", '{ "description": "A wheel" }');

test("with no jobs, each list of them is empty", () => {
  assert.match(lists("web", "sites/app/src/lists.ts"), /const jobs: .* = \{ {2}\};/);
  assert.match(lists("iphone", "pages/iphone/Sources/Lists.swift"), /ownJobs: .* = \[:\]/);
  assert.match(lists("android", `${kotlin}/Lists.kt`), /ownJobs: .* = mapOf\(\n\)/);
});

test("each part and job is listed by the name of its file", () => {
  put("sites/app/src/jobs/share-sheet.ts");
  put("pages/iphone/Sources/jobs/ShareSheet.swift");
  put(`${kotlin}/jobs/ShareSheet.kt`);
  const web = lists("web", "sites/app/src/lists.ts");
  assert.match(web, /import \{ ReviewCards \} from "\.\/review-cards";/);
  assert.match(web, /import \{ shareSheetJob \} from "\.\/jobs\/share-sheet";/);
  assert.match(web, /"App\.ReviewCards": ReviewCards, "App\.Wheel": Wheel /);
  assert.match(web, /"App\.ShareSheet": shareSheetJob /);
  const iphone = lists("iphone", "pages/iphone/Sources/Lists.swift");
  assert.match(iphone, /^import OuroA2UI$/m);
  assert.match(iphone, /"App\.ReviewCards": OuroScreenComponent \{ ReviewCardsPart\(part: \$0\) \},/);
  assert.match(iphone, /"App\.ShareSheet": ShareSheet\.self,/);
  const android = lists("android", `${kotlin}/Lists.kt`);
  assert.match(android, /"App\.ReviewCards" to OuroAppPart\(shape\("App\.ReviewCards"\)\) \{ ReviewCardsPart\(\) \},/);
  assert.match(android, /"App\.ShareSheet" to ShareSheet,/);
  assert.deepEqual(JSON.parse(readFileSync(join(root, "pages/parts/parts.json"), "utf8")), { "App.ReviewCards": { description: "Cards" }, "App.Wheel": { description: "A wheel" } });
});

test("project.yml names no Swift file of today's app, because every page that did would edit the same list", () => {
  const listed = readFileSync(new URL("iphone/project.yml", import.meta.url), "utf8").match(/^\s*- .*Poopalz\/.*\.swift\b/gm) ?? [];
  assert.deepEqual(listed, [], "Link each of these in pages/iphone/Sources/today instead, as pages/README.md says.");
});
