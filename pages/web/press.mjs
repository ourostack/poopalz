// Presses the reaction in a real browser and takes a picture of each look.
import { chromium } from "playwright";
import { preview } from "vite";

const server = await preview({ preview: { port: 4173 } });
const browser = await chromium.launch();
for (const look of ["light", "dark"]) {
  const page = await browser.newPage({ viewport: { width: 393, height: 480 }, deviceScaleFactor: 2, colorScheme: look });
  const wrong = [];
  page.on("console", (line) => line.type() === "error" && wrong.push(line.text()));
  page.on("pageerror", (error) => wrong.push(error.message));
  const see = (words) => page.getByText(words, { exact: true }).waitFor({ timeout: 20_000 });
  try {
    await page.clock.install();
    await page.goto("http://localhost:4173/");
    await see("dropped a stanky one · 6 minutes ago");
    await see("🙌 Maya");
    const drawn = await page.getByRole("button", { name: "React 🙌" }).evaluate((button) => getComputedStyle(button).backgroundColor);
    if (drawn === "rgba(0, 0, 0, 0)") wrong.push("the kit's styles are missing");
    await page.screenshot({ path: `pictures/toilet-${look}.png` });
    await page.getByRole("button", { name: "React 🙌" }).click();
    await see("🙌 You, Maya");
    await page.screenshot({ path: `pictures/toilet-${look}-reacted.png` });
    await page.getByRole("button", { name: "Take back 🙌" }).click();
    await see("🙌 Maya");
    await page.clock.runFor("01:00");
    await see("dropped a stanky one · 7 minutes ago");
    await page.getByRole("button", { name: "React 🙌" }).click();
    await page.clock.runFor("01:00");
    await see("dropped a stanky one · 8 minutes ago");
    await see("🙌 You, Maya");
    await page.clock.fastForward("02:00:00");
    await see("dropped a stanky one · 2 hours ago");
  } catch (error) {
    wrong.push(error.message);
    await page.screenshot({ path: `pictures/failed-${look}.png` });
  }
  if (wrong.length) {
    console.error(look, wrong.join("\n"));
    process.exitCode = 1;
  }
  await page.close();
}
await browser.close();
await server.close();
