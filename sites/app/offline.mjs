// Opens the web app with its server stopped, and moves it to newer builds, in each browser. It needs a finished dist, and the
// server's wrangler, as signin.sh leaves them.
// `node offline.mjs https://app.poopalz.com` checks the live app instead: that it installs, and opens without a connection.
import { execFileSync, spawn } from "node:child_process";
import { appendFileSync, cpSync, mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { chromium, firefox, webkit } from "playwright";

const live = process.argv[2];
const PORT = 8790, APP = live ?? `http://localhost:${PORT}`;
const wrangler = join(process.cwd(), "../../api/node_modules/.bin/wrangler");
const place = live ? undefined : mkdtempSync(join(tmpdir(), "poopalz-"));
let server;

/** Serves this commit's build, changed so that it's build `number`: another page, and another name for its script. `mixed`: one of its files is another build's. */
async function serve(number, mixed = false) {
  await stop();
  const dist = join(place, "dist");
  rmSync(dist, { recursive: true, force: true });
  cpSync("dist", dist, { recursive: true });
  cpSync("wrangler.toml", join(place, "wrangler.toml"));
  const html = readFileSync(join(dist, "index.html"), "utf8");
  const script = html.match(/\/assets\/(index-[^"]+\.js)"/)[1];
  const renamed = script.replace("index-", `index-${number}-`);
  renameSync(join(dist, "assets", script), join(dist, "assets", renamed));
  writeFileSync(join(dist, "index.html"), html.replaceAll(script, renamed).replace("</head>", `<meta name="build" content="${number}"></head>`));
  execFileSync("node", ["write-worker.mjs", dist], { stdio: "inherit" });
  if (mixed) appendFileSync(join(dist, "look.js"), "// Another build's.\n");
  server = spawn(wrangler, ["dev", "--port", PORT, "--inspector-port", PORT + 100], { cwd: place, stdio: "ignore", detached: true });
  await until("the server", () => answers());
}

async function stop() {
  if (!server) return;
  process.kill(-server.pid);
  server = undefined;
  await until("the server to stop", async () => !(await answers()));
}

const answers = () => fetch(`${APP}/version.txt`).then(() => true, () => false);

async function until(what, look) {
  for (const end = Date.now() + 60_000; Date.now() < end; await new Promise((next) => setTimeout(next, 200))) if (await look()) return;
  throw new Error(`Waited a minute for ${what}.`);
}

const see = (page, words) => page.getByText(words, { exact: true }).waitFor({ timeout: 20_000 });
const build = (page, number) => page.locator(`meta[name=build][content="${number}"]`).waitFor({ state: "attached", timeout: 20_000 });
const same = (what, found, wanted) => {
  if (JSON.stringify(found) !== JSON.stringify(wanted)) throw new Error(`${what}: ${JSON.stringify(found)}, not ${JSON.stringify(wanted)}`);
};

/** Which build the page would open as now. */
const kept = (page) => page.evaluate(() => fetch("/signin").then((page) => page.text()).then((html) => html.match(/name="build" content="(\d)"/)?.[1]));
const settled = (page) => until("the new version to be taken or turned down", () => page.evaluate(async () => !(await navigator.serviceWorker.getRegistration()).installing));
const update = (page) => page.evaluate(async () => void (await (await navigator.serviceWorker.getRegistration()).update()));

async function first(page) {
  await page.goto(APP);
  await see(page, "Who goes there?");
  await see(page, "This is a preview. You can sign in, but the pals are made up and your log isn't kept yet.");
  await page.waitForFunction(() => navigator.serviceWorker.controller?.state === "activated", undefined, { timeout: 60_000 });
}

/** What Chrome has against installing it. */
async function installs(page) {
  const chrome = await page.context().newCDPSession(page);
  const { data, errors } = await chrome.send("Page.getAppManifest");
  same("The manifest's name", JSON.parse(data || "{}").name, "Poopalz");
  same("What's wrong with the manifest", errors, []);
  const { installabilityErrors } = await chrome.send("Page.getInstallabilityErrors");
  // Playwright's windows are all private ones.
  same("Why it can't be installed", installabilityErrors.map((error) => error.errorId).filter((id) => id !== "in-incognito"), []);
}

async function withoutConnection(page) {
  same("Reaching the server", await page.evaluate(() => fetch("/version.txt").then(() => true, () => false)), false);
  await page.goto(APP);
  await see(page, "Who goes there?");
  same("Where / leads", new URL(page.url()).pathname, "/signin");
  await page.goto(`${APP}/toilet`);
  await see(page, "dropped a stanky one · 6 minutes ago");
}

async function builds(page, kind) {
  await serve(1);
  await first(page);
  await build(page, 1);
  if (kind === chromium) await installs(page);
  await stop();
  await withoutConnection(page);

  // Somebody opens it after a deploy.
  await serve(2);
  await page.goto(APP);
  await build(page, 2);
  await see(page, "Who goes there?");

  // A deploy that isn't all there yet.
  await serve(3, true);
  await update(page);
  await settled(page);
  same("The version kept", await kept(page), "2");
  await stop();
  await withoutConnection(page);

  // A deploy while somebody is in the middle of something.
  await serve(4);
  await page.goto(APP);
  await until("build 4", async () => (await kept(page).catch(() => "")) === "4");
  await build(page, 4);
  const box = page.getByLabel("Phone number or email");
  await box.pressSequentially("pal@example.com");
  await serve(5);
  await update(page);
  await until("build 5", async () => (await kept(page)) === "5");
  await page.waitForTimeout(1000);
  same("What was typed", await box.inputValue(), "pal@example.com");
  await build(page, 4);

  await stop();
  await page.goto(APP);
  await build(page, 5);
  await withoutConnection(page);
}

mkdirSync("pictures", { recursive: true });
try {
  for (const kind of live ? [chromium] : [chromium, firefox, webkit]) {
    // Playwright's usual Chromium has nothing against installing anything.
    const browser = await kind.launch(kind === chromium ? { channel: "chromium" } : {});
    const context = await browser.newContext({ viewport: { width: 390, height: 844 } });
    const page = await context.newPage();
    const wrong = [];
    page.on("pageerror", (error) => wrong.push(error.message));
    await page.addInitScript(() => addEventListener("securitypolicyviolation", (event) => console.error("refused", event.violatedDirective, event.blockedURI)));
    page.on("console", (line) => /^refused/.test(line.text()) && wrong.push(line.text()));
    try {
      if (live) {
        // Cloudflare can take a moment to have every file of a new version everywhere.
        for (let tries = 5; ; tries--) {
          try {
            await first(page);
            break;
          } catch (error) {
            if (tries === 1) throw error;
          }
        }
        await installs(page);
        await context.setOffline(true);
        await withoutConnection(page);
      } else {
        await builds(page, kind);
      }
    } catch (error) {
      wrong.push(error.message);
    }
    console.log(wrong.length ? "✗" : "✓", kind.name(), "without a connection", wrong.join("\n"));
    if (wrong.length) process.exitCode = 1;
    await page.screenshot({ path: `pictures/offline-${kind.name()}${wrong.length ? "-failed" : ""}.png` });
    await browser.close();
  }
} finally {
  await stop();
  if (place) rmSync(place, { recursive: true });
}
