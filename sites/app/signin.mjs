// Signs made-up people in, in each browser, at the web app's own address: the app and the server both run here as Cloudflare
// runs them, and the code is read from the email the server sends. It needs this machine to answer for app.poopalz.com and
// api.poopalz.com on port 443; signin.sh sets that up.
import { execFileSync, spawn } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { request } from "node:http";
import { createServer } from "node:https";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { chromium, firefox, webkit } from "playwright";

const APP = "https://app.poopalz.com";
const api = "../../api", wrangler = join(process.cwd(), api, "node_modules/.bin/wrangler");
const ports = { "app.poopalz.com": 8787, "api.poopalz.com": 8788 };

let said = "";
const servers = [];
function serve(folder, port, ...more) {
  const server = spawn(wrangler, ["dev", "--port", port, "--inspector-port", port + 100, ...more], { cwd: folder, stdio: ["ignore", "pipe", "pipe"], detached: true });
  for (const stream of [server.stdout, server.stderr]) stream.on("data", (words) => (said += words));
  server.on("exit", (code) => code && console.error(`The server in ${folder} stopped with ${code}. pictures/signin.log says why.`));
  servers.push(server);
}

const keys = mkdtempSync(join(tmpdir(), "poopalz-"));
const [key, cert] = [join(keys, "key"), join(keys, "cert")];
execFileSync("openssl", ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1", "-subj", "/CN=app.poopalz.com", "-keyout", key, "-out", cert], { stdio: "ignore" });
const front = createServer({ key: readFileSync(key), cert: readFileSync(cert) }, (asked, answer) => {
  const { method, url, headers } = asked;
  const inside = request({ host: "127.0.0.1", port: ports[headers.host], method, path: url, headers }, (back) => {
    answer.writeHead(back.statusCode, back.headers);
    back.pipe(answer);
  });
  inside.on("error", () => answer.destroy());
  asked.pipe(inside);
});

async function until(what, look) {
  for (const end = Date.now() + 60_000; Date.now() < end; await new Promise((next) => setTimeout(next, 200))) {
    const found = await look();
    if (found) return found;
  }
  throw new Error(`Waited a minute for ${what}.`);
}

/** The code in the latest email to this address, once one has come after `from`. */
const codeFor = (address, from) => until(`an email to ${address}`, () => {
  const mail = said.slice(from).split("send_email binding called").slice(1).findLast((mail) => mail.includes(address));
  const file = mail?.match(/Text: (\S+)/)?.[1];
  return file && readFileSync(file, "utf8").match(/(?<![\w-])\d{6}(?![\w-])/)?.[0];
});

const cases = {
  async "somebody new"({ page, see, picture, address, name }) {
    await page.goto(APP);
    await see("Who goes there?");
    await picture("1-address");
    await page.getByLabel("Phone number or email").fill(address);
    const button = page.getByRole("button", { name: "Email me a code" });
    await button.waitFor();

    await page.context().setOffline(true);
    await button.click();
    await see("Can't reach Poopalz right now. Try again in a moment.");
    await picture("2-offline");
    await page.context().setOffline(false);

    const from = said.length;
    await button.click();
    await see("Check your email");
    const code = await codeFor(address, from);
    await picture("3-code");
    // Nobody clicks a box first: typing starts in it.
    await page.keyboard.type(String((Number(code) + 1) % 1_000_000).padStart(6, "0"));
    await see("That code didn't work. Check it, or send a new one.");
    await picture("4-wrong-code");
    await page.keyboard.type(code);

    await see("What should your pals call you?");
    await page.keyboard.type(name);
    await picture("5-name");
    await page.getByRole("button", { name: "That's me" }).click();
    await see("To all 2 pals");
  },

  async "the same person in another browser"({ page, see, address }) {
    await page.goto(APP);
    await page.getByLabel("Phone number or email").fill(address);
    const from = said.length;
    await page.getByRole("button", { name: "Email me a code" }).click();
    await see("Check your email");
    await page.keyboard.type(await codeFor(address, from));
    await see("To all 2 pals");
  },
};

mkdirSync("pictures", { recursive: true });
try {
  execFileSync(wrangler, ["d1", "migrations", "apply", "poopalz", "--local"], { cwd: api, stdio: "inherit" });
  serve(api, 8788, "--var", "CONTACT_PEPPER:a test pepper");
  serve(".", 8787);
  front.listen(443);
  for (const port of Object.values(ports)) await until(`port ${port}`, () => fetch(`http://127.0.0.1:${port}/`, { redirect: "manual" }).then(() => true, () => false));

  for (const kind of [chromium, firefox, webkit]) {
    const browser = await kind.launch();
    const address = `${kind.name()}@example.com`;
    // Their handle is made from their name, and nobody can have somebody else's.
    const pal = `Test ${kind.name()}`;
    // A phone in the light, then a computer in the dark.
    for (const [name, use] of Object.entries(cases)) {
      const first = name === "somebody new";
      const context = await browser.newContext({
        ignoreHTTPSErrors: true, colorScheme: first ? "light" : "dark", viewport: first ? { width: 390, height: 844 } : { width: 1280, height: 800 },
      });
      const page = await context.newPage();
      const wrong = [];
      let pictured = false;
      page.on("pageerror", (error) => wrong.push(error.message));
      // A browser also says when a request fails, which these mean to happen.
      page.on("console", (line) => line.type() === "error" && /^(refused|problems)|WebAssembly|Error:/.test(line.text())
        // How Firefox says it.
        && !line.text().includes("CORS request did not succeed")
        // Playwright puts an empty style in the page for each picture it takes in WebKit.
        && !(pictured && line.text().startsWith("refused style-src-elem inline")) && wrong.push(line.text()));
      await page.addInitScript(() => addEventListener("securitypolicyviolation", (event) => console.error("refused", event.violatedDirective, event.blockedURI, event.sample)));
      const picture = async (step) => {
        pictured = true;
        await page.screenshot({ path: `pictures/signin-${kind.name()}-${step}.png`, animations: "disabled" });
        pictured = false;
      };
      try {
        await use({ page, address, name: pal, picture, see: (words) => page.getByText(words, { exact: true }).waitFor({ timeout: 20_000 }) });
      } catch (error) {
        wrong.push(error.message);
        await picture(`failed-${name.replaceAll(" ", "-")}`);
      }
      console.log(wrong.length ? "✗" : "✓", kind.name(), name, wrong.join("\n"));
      if (wrong.length) process.exitCode = 1;
      await context.close();
    }
    await browser.close();
  }
} finally {
  writeFileSync("pictures/signin.log", said);
  front.close();
  for (const { pid, exitCode } of servers) if (exitCode === null) process.kill(-pid);
}
