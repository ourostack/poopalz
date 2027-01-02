// Uses each page in a real browser, light and dark, and takes its pictures, at a phone's size: `look.sh seen` takes the colour there is most of for the page. Every file in press/ is one page's.
import { readdir } from "node:fs/promises";
import { chromium } from "playwright";
import { preview } from "vite";

const server = await preview({ preview: { port: 4173 } });
const browser = await chromium.launch();
for (const file of (await readdir("press")).sort()) {
  const { default: press } = await import(`./press/${file}`);
  const name = file.replace(".mjs", "");
  for (const look of ["light", "dark"]) {
    const page = await browser.newPage({ baseURL: "http://localhost:4173", viewport: { width: 393, height: 852 }, deviceScaleFactor: 2, colorScheme: look });
    const wrong = [];
    page.on("console", (line) => line.type() === "error" && wrong.push(line.text()));
    page.on("pageerror", (error) => wrong.push(error.message));
    // Without this, a button that has just become ready is still fading in.
    const picture = (state) => page.screenshot({ animations: "disabled", path: `pictures/${[name, look, state].filter(Boolean).join("-")}.png` });
    try {
      // `wrong` holds what the console said was wrong. A page that means it to takes it out.
      await press({ page, wrong, picture, see: (words) => page.getByText(words, { exact: true }).waitFor({ timeout: 20_000 }) });
    } catch (error) {
      wrong.push(error.message);
      await page.screenshot({ path: `pictures/failed-${name}-${look}.png` });
    }
    if (wrong.length) {
      console.error(name, look, wrong.join("\n"));
      process.exitCode = 1;
    }
    await page.close();
  }
}
await browser.close();
await server.close();
