// Fails when the header's logo is gone, cut off or covered (#491), or a button runs off the screen or can't be tapped
// (#516), on a narrow phone with large text.
// node large-text.mjs <where check.ts is, for its Playwright> <folder for pictures> <page>...
import { createRequire } from "node:module";
import { mkdirSync } from "node:fs";

const [check, out, ...pages] = process.argv.slice(2);
if (!pages.length) { console.error("usage: large-text.mjs <check.ts> <out> <page>..."); process.exit(2); }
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
  const width = Math.round(box.width);
  let buttons = 0;
  for (const button of document.querySelectorAll('[data-ouro="button"]')) {
    if (!button.checkVisibility({ visibilityProperty: true })) continue;
    buttons++;
    button.scrollIntoView({ block: "center", behavior: "instant" });
    const b = button.getBoundingClientRect();
    const name = `the button "${button.textContent.trim()}"`;
    if (b.left < -0.5 || b.right > innerWidth + 0.5) wrong.push(`${name} runs off the screen`);
    const words = document.createRange();
    words.selectNodeContents(button);
    const w = words.getBoundingClientRect();
    if (w.left < b.left - 0.5 || w.right > b.right + 0.5 || w.top < b.top - 0.5 || w.bottom > b.bottom + 0.5) wrong.push(`the words of ${name} run out of it`);
    const over = document.elementFromPoint(b.x + b.width / 2, b.y + b.height / 2);
    if (!button.contains(over)) wrong.push(`a tap on the middle of ${name} hits "${over?.textContent.trim().slice(0, 40) || over?.tagName}"`);
    const texts = document.createTreeWalker(button, NodeFilter.SHOW_TEXT);
    for (let text; (text = texts.nextNode()); ) {
      for (const { 0: word, index } of text.data.matchAll(/[\p{L}\p{N}'’]+/gu)) {
        words.setStart(text, index);
        words.setEnd(text, index + word.length);
        if (new Set([...words.getClientRects()].map((line) => Math.round(line.top))).size > 1) wrong.push(`${name} splits "${word}" over two lines`);
      }
    }
  }
  scrollTo({ top: 0, behavior: "instant" });
  if (!buttons) wrong.push("there is no button");
  return { wrong, width, buttons };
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
      const { wrong, width: wide, buttons } = await page.evaluate(look, SMALLEST);
      const name = `${new URL(url).host}${new URL(url).pathname}`.replace(/[^\w.]+/g, "-").replace(/-$/, "");
      if (wrong.length || url === pages[0]) await page.screenshot({ path: `${out}/${name}-${width}-text-x${text}.png` });
      console.log(`${wrong.length ? "FAIL" : "ok  "} ${url} ${width}px, text x${text}: ${wrong.join("; ") || `logo ${wide}px wide, ${buttons} button${buttons === 1 ? "" : "s"}`}`);
      failed += wrong.length ? 1 : 0;
    }
  }
  await browser.close();
}
if (failed) { console.log(`::error::The logo or a button is missing, cut off or can't be tapped in ${failed} of the sizes above.`); process.exit(1); }
