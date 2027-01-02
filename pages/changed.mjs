// Did anything the shared pages are made from change since a commit? Says yes or no: node pages/changed.mjs <commit>
// Only a clear no lets the-toilet.yml skip them, so whatever goes wrong here is a yes.
import { spawnSync } from "node:child_process";
import { existsSync, lstatSync, readdirSync, readlinkSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

// A file borrowed from today's app isn't listed: its link in pages/iphone/Sources/today says where it is. Anything else added
// here also goes in `paths` in .github/workflows/the-toilet.yml, which already has all of Poopalz/.
const reads = [
  "Packages/PoopalzPages",
  "Packages/PoopalzLog",
  "Packages/PoopalzCore/Package.swift",
  "Packages/PoopalzCore/Sources/PoopalzRules",
  "Poopalz/Resources/Assets.xcassets",
  "api/test/log-vectors.json",
  "pages",
  "sites/app",
  ".github/actions/select-xcode",
  ".github/workflows/the-toilet.yml",
  ".github/workflows/press-on-iphone.yml",
];

const root = fileURLToPath(new URL("..", import.meta.url));
const today = "pages/iphone/Sources/today";
// Read as written, so a link whose file was moved away still says which file that was.
const borrowed = (existsSync(join(root, today)) ? readdirSync(join(root, today)) : [])
  .filter((name) => lstatSync(join(root, today, name)).isSymbolicLink())
  .map((name) => join(today, readlinkSync(join(root, today, name))));
const { status } = spawnSync("git", ["diff", "--quiet", process.argv[2], "HEAD", "--", ...reads, ...borrowed], { cwd: root, stdio: ["ignore", "ignore", "inherit"] });
console.log(status === 0 ? "no" : "yes");
