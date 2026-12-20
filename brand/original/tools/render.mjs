#!/usr/bin/env node
// render.mjs: render the PNGs in brand/original/png/ from the SVGs in brand/original/svg/.
// Needs Playwright (any install; set PLAYWRIGHT=/path/to/playwright/index.mjs if it isn't resolvable) and
// Google Chrome, plus ImageMagick (`magick`) to strip the alpha channel from the app icon. No network.
//
//   node brand/original/tools/render.mjs

import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const pw = await import(process.env.PLAYWRIGHT || 'playwright').catch(() => import('/opt/homebrew/lib/node_modules/playwright/index.mjs'));
const chrome = process.env.CHROME || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';

const jobs = [
  { svg: 'app-icon.svg', out: 'AppIcon-1024.png', w: 1024, h: 1024, noAlpha: true },
  { svg: 'app-icon.svg', out: 'apple-touch-icon-180.png', w: 180, h: 180, noAlpha: true },
  { svg: 'og-pals.svg', out: 'og-pals-1200x630.png', w: 1200, h: 630, noAlpha: true },
];

fs.mkdirSync(path.join(ROOT, 'png'), { recursive: true });
const browser = await pw.chromium.launch({ executablePath: chrome, args: ['--mute-audio'] });
const page = await browser.newPage();
for (const j of jobs) {
  const svg = fs.readFileSync(path.join(ROOT, 'svg', j.svg));
  await page.setViewportSize({ width: j.w, height: j.h });
  await page.setContent(`<html><body style="margin:0"><img style="display:block;width:${j.w}px;height:${j.h}px" src="data:image/svg+xml;base64,${svg.toString('base64')}"></body></html>`);
  await page.waitForTimeout(50);
  const out = path.join(ROOT, 'png', j.out);
  await page.screenshot({ path: out });
  if (j.noAlpha) execFileSync('magick', [out, '-background', '#fcf5eb', '-alpha', 'remove', '-alpha', 'off', 'PNG24:' + out]);
  console.log('png/' + j.out);
}
await browser.close();
