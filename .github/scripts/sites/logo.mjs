// Fails when the header's logo is gone, cut off or covered on a narrow phone with large text (#491).
// node logo.mjs <where check.ts is, for its Playwright> <folder for pictures> <page>...
import { createRequire } from "node:module";
import { mkdirSync } from "node:fs";

const [check, out, ...pages] = process.argv.slice(2);
if (!pages.length) { console.error("usage: logo.mjs <check.ts> <out> <page>..."); process.exit(2); }
const { chromium } = createRequire(check)("playwright");
mkdirSync(out, { recursive: true });

// 137 is a 412-wide phone with the browser's own zoom at 300%, which narrows the page instead of growing the rem.
const cases = [
  { text: 1, widths: [137, 320, 412] },
  { text: 1.25, widths: [320, 360, 412] },
  { text: 2, widths: [320, 360, 412] },
  { text: 3, widths: [320, 360, 412] },
];
const SMALLEST = 48;

const look = (smallest) => {
  const link = document.querySelector("header .logo");
  const img = link?.querySelector("img");
  if (!img) return { wrong: ["there is no logo"] };
  const box = img.getBoundingClientRect();
  const wrong = [];
  if (!img.naturalWidth) wrong.push("its picture didn't load");
  if (box.width < smallest) wrong.push(`it is ${Math.round(box.width)}px wide, under ${smallest}`);
  if (box.left < -0.5 || box.right > innerWidth + 0.5) wrong.push("it runs off the screen");
  if (document.elementFromPoint(box.x + box.width / 2, box.y + box.height / 2)?.closest(".logo") !== link) wrong.push("a tap on its middle misses it");
  const logo = link.getBoundingClientRect();
  for (const other of document.querySelectorAll("header > :not(.logo)")) {
    const o = other.getBoundingClientRect();
    if (Math.min(logo.right, o.right) - Math.max(logo.left, o.left) > 1 && Math.min(logo.bottom, o.bottom) - Math.max(logo.top, o.top) > 1) wrong.push(`it overlaps "${other.textContent.trim()}"`);
  }
  return { wrong, width: Math.round(box.width) };
};

let failed = 0;
for (const { text, widths } of cases) {
  // The text size a person sets in their browser, not a style of ours on the page.
  const browser = await chromium.launch({ args: [`--blink-settings=defaultFontSize=${16 * text}`] });
  const page = await browser.newPage();
  for (const url of pages) {
    await page.setViewportSize({ width: widths[0], height: 800 });
    await page.goto(url, { waitUntil: "load" });
    const root = await page.evaluate(() => parseFloat(getComputedStyle(document.documentElement).fontSize));
    if (Math.abs(root - 16 * text) > 0.5) throw new Error(`${url}: text is ${root}px where ${16 * text}px was set, so this checked nothing`);
    for (const width of widths) {
      await page.setViewportSize({ width, height: 800 });
      const { wrong, width: wide } = await page.evaluate(look, SMALLEST);
      const name = `${new URL(url).host}${new URL(url).pathname}`.replace(/[^\w.]+/g, "-").replace(/-$/, "");
      if (wrong.length || url === pages[0]) await page.screenshot({ path: `${out}/${name}-${width}-text-x${text}.png` });
      console.log(`${wrong.length ? "FAIL" : "ok  "} ${url} ${width}px, text x${text}: ${wrong.join("; ") || `logo ${wide}px wide`}`);
      failed += wrong.length ? 1 : 0;
    }
  }
  await browser.close();
}
if (failed) { console.log(`::error::The header's logo is missing or can't be tapped in ${failed} of the sizes above.`); process.exit(1); }
