// Two people use the app's own client against this checkout's API, on Linux: does the server still answer in a way that an app
// already on somebody's phone can read? It takes minutes and no Mac, so a server change can wait for it before it merges.
//
//   node scripts/released-app/run.mjs testflight/85   # that build's client
//   node scripts/released-app/run.mjs                 # this checkout's client, so the next build's works too
//
// Walk.swift is what they do. A build brings its own, because the client's functions change from build to build.
import { spawn, spawnSync } from "node:child_process";
import { cpSync, existsSync, mkdirSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import http from "node:http";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url)), root = path.join(here, "../.."), build = path.join(root, "build/released-app");
const [HELPER, API, LINES] = [8790, 8791, 8792];
const run = (command, args, options = {}) => {
  const { status } = spawnSync(command, args, { cwd: root, stdio: "inherit", ...options });
  if (status !== 0) throw new Error(`${command} ${args.join(" ")} ended with ${status}`);
};

const tag = process.argv[2];
let from = root;
if (tag) {
  from = path.join(root, "build/released-app-source");
  rmSync(from, { recursive: true, force: true });
  run("git", ["worktree", "prune"]);
  run("git", ["worktree", "add", "--detach", "--force", from, tag]);
}

// The client as it is, with three stand-ins for what only Apple has: CryptoKit, zlib on NSData, and networking inside Foundation.
const sources = path.join(build, "Sources");
rmSync(sources, { recursive: true, force: true });
mkdirSync(sources, { recursive: true });
const targets = readdirSync(path.join(from, "Packages/PoopalzCore/Sources"));
for (const target of targets) cpSync(path.join(from, "Packages/PoopalzCore/Sources", target), path.join(sources, target), { recursive: true });
for (const file of readdirSync(sources, { recursive: true }).filter((name) => name.endsWith(".swift"))) {
  const at = path.join(sources, file);
  writeFileSync(at, readFileSync(at, "utf8").replace(/^import CryptoKit$/m, "import Crypto").replace(/^import Foundation$/m, "import Foundation\nimport FoundationNetworking"));
}
cpSync(path.join(here, "OnLinux.swift"), path.join(sources, "PoopalzCore/OnLinux.swift"));
const its = path.join(from, "scripts/released-app/Walk.swift");
mkdirSync(path.join(sources, "Walk"));
cpSync(existsSync(its) ? its : path.join(here, "Walk.swift"), path.join(sources, "Walk/Walk.swift"));
const rules = targets.includes("PoopalzRules");
// The lines pals get moved from PoopalzCore to PoopalzRules, and older releases still have them in the first.
const shared = existsSync(path.join(sources, "PoopalzRules/lines.json")), resources = existsSync(path.join(sources, "PoopalzCore/Resources"));
writeFileSync(path.join(build, "Package.swift"), `// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "ReleasedApp", dependencies: [.package(url: "https://github.com/apple/swift-crypto.git", exact: "3.15.0")], targets: [
    ${rules ? `.target(name: "PoopalzRules"${shared ? ', resources: [.embedInCode("lines.json")]' : ""}),` : ""}
    .target(name: "PoopalzCore", dependencies: [${rules ? '"PoopalzRules", ' : ""}.product(name: "Crypto", package: "swift-crypto")]${resources ? ', resources: [.process("Resources")]' : ""}),
    .executableTarget(name: "Walk", dependencies: ["PoopalzCore"]),
], swiftLanguageModes: [.v5]) // In Swift 6 mode the Linux CryptoKit's types aren't Sendable, though Apple's are.
`);
run("swift", ["build", "--build-system", "native", "--product", "Walk"], { cwd: build });

// Linux's URLSession has no WebSockets, so the loo's lines are held here. What goes over them is still the client's own.
const lines = new Map();
const helper = http.createServer(async (request, response) => {
  const url = new URL(request.url, "http://lines"), answer = (status, body = "") => { response.writeHead(status); response.end(body); };
  const name = url.searchParams.get("who");
  if (url.pathname === "/open") {
    const socket = new WebSocket(`ws://127.0.0.1:${API}${url.searchParams.get("path")}`, { headers: { authorization: request.headers.authorization } });
    const line = { socket, heard: [] };
    socket.addEventListener("message", ({ data }) => { if (data !== "pong") line.heard.push(data); });
    socket.addEventListener("open", () => { lines.set(name, line); answer(200); });
    socket.addEventListener("error", () => { if (!response.headersSent) answer(502); });
    return;
  }
  const line = lines.get(name);
  if (!line) return answer(404);
  if (url.pathname === "/heard") return line.heard.length ? answer(200, line.heard.shift()) : answer(204);
  let said = "";
  for await (const part of request) said += part;
  line.socket.send(said);
  answer(200);
}).listen(LINES, "127.0.0.1");

const api = spawn("node", ["scripts/walk-api.mjs"], { cwd: root, env: { ...process.env, OURO_BACKEND_PORT: String(HELPER), OURO_BACKEND_PORT_2: String(API) }, stdio: "inherit" });
let status = 1;
try {
  for (let tries = 0; ; tries++) {
    if (await fetch(`http://127.0.0.1:${HELPER}/ready`).then((r) => r.ok, () => false)) break;
    if (tries > 120 || api.exitCode !== null) throw new Error("the API never started");
    await new Promise((r) => setTimeout(r, 1000));
  }
  const walk = spawn(path.join(build, ".build/debug/Walk"), [], { stdio: "inherit" });
  const late = setTimeout(() => walk.kill(), 180_000);
  status = await new Promise((r) => walk.on("exit", (code) => r(code ?? 1)));
  clearTimeout(late);
} finally {
  helper.close();
  // The next walk uses the same ports, so this one's API has to be gone.
  if (api.exitCode === null) { api.kill("SIGTERM"); await new Promise((r) => api.on("exit", r)); }
}
console.log(status === 0 ? `${tag ?? "This checkout"}'s client works with this server.` : `::error::${tag ?? "This checkout"}'s client doesn't work with this server. What it was doing is the last line above.`);
process.exit(status);
