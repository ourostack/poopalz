// Fails when the header's logo is gone, cut off or covered (#491), or a button runs off the screen or can't be tapped
// (#516), or a page scrolls sideways or squeezes its words apart (#536), on a narrow phone with large text.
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
  const over = document.documentElement.scrollWidth - innerWidth;
  if (over > 1) {
    const past = (el) => { const r = document.createRange(); r.selectNodeContents(el); return Math.max(el.getBoundingClientRect().right, r.getBoundingClientRect().right); };
    const wide = [...document.body.querySelectorAll("*")].filter((el) => past(el) > innerWidth + 1);
    const names = wide.filter((el) => !wide.some((other) => other !== el && el.contains(other))).map((el) => `${el.tagName.toLowerCase()}${el.classList[0] ? `.${el.classList[0]}` : ""} "${el.textContent.trim().slice(0, 30)}" by ${Math.round(past(el) - innerWidth)}px`);
    wrong.push(`the page scrolls ${over}px sideways: ${names.slice(0, 6).join(", ")}`);
  }
  // A word about as wide as the screen may break, but one that splits with room to spare is in a column squeezed too thin. Long words
  // may break with a hyphen anywhere, so hyphens are off while this looks. The sites'
  // security policy refuses a <style> element, but allows a sheet made this way.
  const hyphens = new CSSStyleSheet();
  hyphens.replaceSync("* { hyphens: manual !important; }");
  document.adoptedStyleSheets.push(hyphens);
  const split = new Set();
  const all = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
  const part = document.createRange();
  for (let text; (text = all.nextNode()); ) {
    let el = text.parentElement;
    if (!el.checkVisibility({ visibilityProperty: true })) continue;
    while (el && el.offsetWidth !== 1) el = el.parentElement;
    if (el) continue; // Text for screen readers only, or for nobody, sits in a box 1px wide.
    for (const { 0: word, index } of text.data.matchAll(/\S+/g)) {
      if (!/[\p{L}\p{N}]/u.test(word) || /[-–—/]/.test(word)) continue;
      part.setStart(text, index);
      part.setEnd(text, index + word.length);
      const lines = [...part.getClientRects()];
      if (new Set(lines.map((line) => Math.round(line.top))).size > 1 && lines.reduce((sum, line) => sum + line.width, 0) < innerWidth * 0.6) split.add(word);
    }
  }
  document.adoptedStyleSheets = document.adoptedStyleSheets.filter((sheet) => sheet !== hyphens);
  if (split.size) wrong.push(`it splits words that have room to fit: ${[...split].slice(0, 8).join(", ")}`);
  const width = Math.round(box.width);
  let buttons = 0;
  for (const button of document.querySelectorAll('button, [data-ouro="button"]')) {
    if (!button.checkVisibility({ visibilityProperty: true })) continue;
    buttons++;
    button.scrollIntoView({ block: "center", behavior: "instant" });
    scrollTo({ left: 0, behavior: "instant" });
    const b = button.getBoundingClientRect();
    const name = `the button "${button.innerText?.trim().replace(/\s+/g, " ") || button.className}"`;
    const faults = new Set();
    const onScreen = (r) => { if (r.left < -0.5 || r.right > innerWidth + 0.5) faults.add(`${name} runs off the screen`); };
    const tap = (x, y, where) => {
      // A button can be taller than the screen, so bring the point into view first.
      const from = scrollY;
      if (y < 0 || y >= innerHeight) scrollBy({ top: y - innerHeight / 2, behavior: "instant" });
      const over = document.elementFromPoint(x, y - (scrollY - from));
      scrollTo({ top: from, left: 0, behavior: "instant" });
      if (!button.contains(over)) faults.add(`a tap on the ${where} of ${name} hits "${over?.textContent.trim().slice(0, 40) || over?.tagName}"`);
    };
    onScreen(b);
    for (const [x, y, where] of [[0.5, 0.5, "middle"], [0.5, 0.1, "top"], [0.5, 0.9, "bottom"], [0.1, 0.5, "left"], [0.9, 0.5, "right"]]) tap(b.x + b.width * x, b.y + b.height * y, where);
    const words = document.createRange();
    if (button.dataset.ouro === "button") {
      words.selectNodeContents(button);
      const w = words.getBoundingClientRect();
      if (w.left < b.left - 0.5 || w.right > b.right + 0.5 || w.top < b.top - 0.5 || w.bottom > b.bottom + 0.5) faults.add(`the words of ${name} run out of it`);
    }
    const texts = document.createTreeWalker(button, NodeFilter.SHOW_TEXT);
    for (let text; (text = texts.nextNode()); ) {
      if (!text.parentElement.checkVisibility({ visibilityProperty: true })) continue;
      for (const { 0: word, index } of text.data.matchAll(/[\p{L}\p{N}'’]+/gu)) {
        words.setStart(text, index);
        words.setEnd(text, index + word.length);
        const lines = [...words.getClientRects()];
        if (!lines.length) continue;
        if (new Set(lines.map((line) => Math.round(line.top))).size > 1) faults.add(`${name} splits "${word}" over two lines`);
        // Send's words sit on a shape of their own, wider than the button they're in.
        let shape = text.parentElement;
        while (shape !== button && getComputedStyle(shape).backgroundColor === "rgba(0, 0, 0, 0)") shape = shape.parentElement;
        const s = shape.getBoundingClientRect();
        for (const line of lines) {
          if (line.left < s.left - 0.5 || line.right > s.right + 0.5) faults.add(`the word "${word}" of ${name} runs out of it`);
          for (const x of [line.left + 1, line.x + line.width / 2, line.right - 1]) tap(x, line.y + line.height / 2, `word "${word}"`);
        }
        for (let part = text.parentElement; part !== button; part = part.parentElement) onScreen(part.getBoundingClientRect());
      }
    }
    wrong.push(...faults);
  }
  scrollTo({ top: 0, left: 0, behavior: "instant" });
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
if (failed) { console.log(`::error::The logo or a button is missing, cut off or can't be tapped, or the page scrolls sideways or splits words that have room to fit, in ${failed} of the sizes above.`); process.exit(1); }
