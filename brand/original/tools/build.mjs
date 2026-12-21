#!/usr/bin/env node
// build.mjs: build brand/original/svg/*.svg and palette.json from Ari's own vectors in brand/original/source/.
//
//   node brand/original/tools/build.mjs            (writes svg/ and palette.json)
//   node brand/original/tools/build.mjs --catalog  (also copies the art into the app's asset catalog)
//
// Every pal path (body, eyes, mouth, legs, arms, hands, high-five lines) and every wordmark letter comes
// unchanged from "PooPalz logo.svg" (Sketch 3.7 export, 2016). UI glyphs come from the 2019 Sketch file via
// sketch-export.mjs. What this script changes is styling and composition only; see ../README.md.
// The output SVGs avoid filters, masks, <use> and CSS so CoreSVG (asset catalogs) renders them the same as browsers.

import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const REPO = path.resolve(ROOT, '../..');
const SRC = path.join(ROOT, 'source');
const OUT = path.join(ROOT, 'svg');
const SKETCH = path.join(SRC, 'PooPalz (re)design.sketch-json');
fs.mkdirSync(OUT, { recursive: true });

const logo = fs.readFileSync(path.join(SRC, 'PooPalz logo.svg'), 'utf8');
const lines = logo.split('\n');
const dOf = (id) => { const m = new RegExp(`d="([^"]+)"[^>]*id="${id}"`).exec(logo); if (!m) throw new Error('no path ' + id); return m[1]; };
// The source file's lines for one pal's limbs (logo-full-copy > poop-1), ids stripped, fill set by us.
const grab = (from, to) => lines.slice(from - 1, to).join('\n').replace(/ id="[^"]*"/g, '').replace(/fill="#000000"/g, 'fill="LIMB"');

// ---------- palette (all from Ari's files; see palette.json for the layer each comes from) ----------
const C = {
  cream: '#fcf5eb', sand: '#e7e0d5', brown: '#71421d', cocoa: '#441400', caramel: '#9b6c47', bodyDark: '#693f19', bodyLow: '#7c522e',
  limb: '#1f140c', white: '#ffffff', pupilTop: '#000000', pupilBottom: '#2e2e2e',
  rows: ['#4eac63', '#6b8166', '#61afae', '#51554d', '#9c9b00'], wheelCentre: '#61afae',
};
// 2019 wheel ("2a - welcome back copy 7" > wheel > Segments circle), segments 1..12 clockwise from the top.
const WHEEL_2019 = ['#9c9a1e', '#8e9d25', '#81a02f', '#73a33d', '#66a64c', '#59a95d', '#54a260', '#598f53', '#5e7b47', '#64683a', '#69562d', '#704221'];
const POO_TYPES = ['warning', 'gassy', 'baby', 'perfect', 'watery', 'coffee', 'pizza', 'beer', 'stanky', 'giant', 'spicy', 'explosive', 'goodOl'];
const lerpHex = (a, b, t) => '#' + [0, 2, 4].map((i) => Math.round(parseInt(a.slice(1 + i, 3 + i), 16) * (1 - t) + parseInt(b.slice(1 + i, 3 + i), 16) * t).toString(16).padStart(2, '0')).join('');
// 13 slices: resample his 12-step ramp so the first and last colours are exactly his.
const WHEEL = POO_TYPES.map((_, i) => { const t = (i * (WHEEL_2019.length - 1)) / (POO_TYPES.length - 1); const k = Math.min(Math.floor(t), WHEEL_2019.length - 2); return lerpHex(WHEEL_2019[k], WHEEL_2019[k + 1], t - k); });

// ---------- the pal (coordinates: Ari's "poop-1" group, 204 x 228) ----------
const BODY = dOf('path-1');
const MOUTH = dOf('path-8');
const LEGS = grab(73, 78);
const ARM_UP = grab(79, 84); // left side, raised (the high-five arm)
const ARM_DOWN = grab(85, 90); // right side, hanging
const CX = 101.65, CY = 113.71; // centre his rotate(-10) turns about
const MIRROR_X = 183.4; // body spans x 0..183.2; mirror arms across its middle
const mirror = (s) => `<g transform="translate(${MIRROR_X} 0) scale(-1 1)">${s}</g>`;

let gid = 0;
function defsFor(p, dark) {
  // Gradients are in user space of the body (183 x 175), angles from the Sketch fill on "body".
  return `<linearGradient id="${p}b" gradientUnits="userSpaceOnUse" x1="70.4" y1="0" x2="173" y2="234">` +
    `<stop offset="0" stop-color="${C.caramel}"/><stop offset="0.72" stop-color="${C.bodyDark}"/><stop offset="1" stop-color="${C.bodyLow}"/></linearGradient>` +
    `<radialGradient id="${p}s" cx="0.5" cy="0.4" r="0.62"><stop offset="0.72" stop-color="#ffffff"/><stop offset="1" stop-color="#ddd3c7"/></radialGradient>` +
    `<linearGradient id="${p}p" x1="0.5" y1="0.28" x2="0.5" y2="0.94"><stop offset="0" stop-color="${C.pupilTop}"/><stop offset="1" stop-color="${C.pupilBottom}"/></linearGradient>` +
    `<linearGradient id="${p}m" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ddd3c7"/><stop offset="0.38" stop-color="#ffffff"/></linearGradient>` +
    `<clipPath id="${p}c"><path d="${BODY}"/></clipPath>`;
}
function eye(x, closed, p) {
  const ecx = 19.9097, ecy = 26.076;
  if (closed) return `<g transform="translate(${x} 72.8551)"><path d="M${ecx - 15} ${ecy + 3} Q${ecx} ${ecy + 16} ${ecx + 15} ${ecy + 3}" fill="none" stroke="${C.limb}" stroke-width="4.6" stroke-linecap="round"/></g>`;
  return `<g transform="translate(${x} 72.8551)"><ellipse cx="${ecx}" cy="${ecy}" rx="19.8914" ry="25.611" fill="url(#${p}s)"/>` +
    `<ellipse cx="17.3676" cy="26.25" rx="9.9481" ry="15.368" fill="url(#${p}p)" stroke="#000000" stroke-width="1.4516"/></g>`;
}
// The face-and-body ("logo" group in his file). onDark adds a cream outline so it reads on dark brown.
function face(p, { closed = false, onDark = false } = {}) {
  return `<g transform="translate(0.2017 0)">` +
    (onDark ? `<path d="${BODY}" fill="none" stroke="${C.cream}" stroke-width="7" stroke-linejoin="round"/>` : '') +
    `<path d="${BODY}" fill="url(#${p}b)"/>` +
    `<path d="${BODY}" fill="none" stroke="${C.cream}" stroke-opacity="0.3" stroke-width="7.258" clip-path="url(#${p}c)"/>` +
    eye(102.3456, closed, p) + eye(41.5786, closed, p) +
    `<path d="${MOUTH}" fill="url(#${p}m)"/></g>`;
}
// A whole pal in his poop-1 coordinates. arms: 'wave' (his: left up, right down), 'down', 'cheer'.
function pal(p, { arms = 'wave', closed = false, onDark = false, tilt = -10 } = {}) {
  const limb = onDark ? C.cream : C.limb;
  const a = arms === 'wave' ? ARM_UP + ARM_DOWN : arms === 'down' ? mirror(ARM_DOWN) + ARM_DOWN : ARM_UP + mirror(ARM_UP);
  return `<g transform="rotate(${tilt} ${CX} ${CY})">${(LEGS + a).replace(/LIMB/g, limb)}${face(p, { closed, onDark })}</g>`;
}
// His three high-five lines ("Group-2"), in logo-high-five coordinates.
const clap = (col) => `<g transform="translate(227.7545 21.1848)" stroke="${col}" stroke-width="1.6" stroke-linecap="round" fill="none">` +
  `<path d="M10.603 14.591 L14.916 0.775"/><path d="M4.904 14.591 L0.591 0.775"/><path d="M7.654 14.591 L7.654 0.778"/></g>`;
// The two pals high-fiving: his "logo-high-five" group (472 x 264).
function highFive(p, onDark = false) {
  return `<g transform="translate(228.5299 0) translate(18.6962 15.9187)">${pal(p + 'r', { onDark })}</g>` +
    `<g transform="translate(121.1235 130.7415) scale(-1 1) translate(-121.1235 -130.7415) translate(0.1104 0.0963) translate(18.6962 15.9187)">${pal(p + 'l', { onDark })}</g>` +
    clap(onDark ? C.cream : C.limb);
}
const allDefs = (svg) => [...new Set([...svg.matchAll(/url\(#([A-Za-z0-9]+?)[bspmc]\)/g)].map((m) => m[1]))].map((p) => defsFor(p)).join('');
const svgDoc = (vb, body, extra = '') => {
  const [, , w, h] = vb.split(' ').map(Number);
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${vb}" width="${w}" height="${h}">\n<defs>${allDefs(body)}${extra}</defs>\n${body}\n</svg>\n`;
};
const write = (name, s) => { fs.writeFileSync(path.join(OUT, name), s); console.log('svg/' + name); };

// Zs for the sleepy pal: plain strokes, in pal coordinates.
const zee = (x, y, s, col) => `<path d="M${x} ${y} h${s} l${-s} ${s * 1.1} h${s}" fill="none" stroke="${col}" stroke-width="${Math.max(3, s / 4.2)}" stroke-linecap="round" stroke-linejoin="round"/>`;

// ---------- pals ----------
// Single pals stand upright (tilt 0). He tilts each pal -10 degrees only to lean it into the high-five.
const PAL_VB = '-43 -52 270 280'; // same box for every single pal, centred on the body, so poses swap in place
write('pal.svg', svgDoc(PAL_VB, pal('a', { arms: 'down', tilt: 0 })));
write('pal-wave.svg', svgDoc(PAL_VB, pal('a', { arms: 'wave', tilt: 0 }) + `<g transform="translate(-233 -50)">${clap(C.limb)}</g>`));
write('pal-cheer.svg', svgDoc(PAL_VB, pal('a', { arms: 'cheer', tilt: 0 })));
write('pal-sleepy.svg', svgDoc(PAL_VB, pal('a', { arms: 'down', closed: true, tilt: 0 }) + zee(158, -6, 22, C.brown) + zee(186, -29, 15, C.brown) + zee(206, -46, 10, C.brown)));
write('pals-high-five.svg', svgDoc('-4 -4 480 272', highFive('h')));

// ---------- wordmark ----------
const LETTERS = dOf('P----Palz'), OO = dOf('oo'), TAGLINE = dOf('Because-sharing-is-c');
// logo coordinates: "1-poopalz-logo" origin; pals group at translate(165.06, 0.49); tagline y 319..400.
function wordmark(p, { ink = C.brown, onDark = false, tagline = false } = {}) {
  return `<g fill="${ink}"><path d="${LETTERS}" transform="translate(0 21.1073)"/><path d="${OO}"/>${tagline ? `<path d="${TAGLINE}"/>` : ''}</g>` +
    `<g transform="translate(165.0619 0.4899)">${highFive(p, onDark)}</g>`;
}
// The logo file's group sits at y=-21 inside its artboard; these viewBoxes are the visible art.
write('wordmark.svg', svgDoc('-2 -2 1292 300', `<g transform="translate(0 0)">${wordmark('w')}</g>`));
write('wordmark-tagline.svg', svgDoc('-2 -2 1292 404', wordmark('w', { tagline: true })));
write('wordmark-on-dark.svg', svgDoc('-2 -2 1292 300', wordmark('w', { ink: C.cream, onDark: true })));

// ---------- app icon: his 2016/2019 icon ("1024 copy 2"), pals high-fiving on cream, full bleed ----------
// His icon placed the 472-wide high-five group 1570 wide (x3.33) at (-273, 69), bodies cut by the edges.
// Modernized: no baked-in rounded corners, scale 3.0 so faces clear the iOS corner mask.
const ICON_S = 3.0;
const iconArt = (p) => `<g transform="translate(${512 - 236 * ICON_S} ${512 - 130 * ICON_S}) scale(${ICON_S})">${highFive(p)}</g>`;
write('app-icon.svg', svgDoc('0 0 1024 1024', `<rect width="1024" height="1024" fill="${C.cream}"/>` + iconArt('i')));

// ---------- launch: his "1a - launchscreen" (pals high-fiving across the middle of cream) ----------
// As in his artboard, the pals are 1.42x the screen width, centred, so the outer bodies run off both edges.
const LAUNCH_S = (1.419 * 390) / 472;
write('launch.svg', svgDoc('0 0 390 844', `<rect width="390" height="844" fill="${C.cream}"/><g transform="translate(${195 - 236 * LAUNCH_S} ${422 - 132 * LAUNCH_S}) scale(${LAUNCH_S})">${highFive('L')}</g>`));
// LaunchArt: the same pals without the background. iOS draws UILaunchScreen images centred at their point size and
// never scales them down, so it is 272pt wide: both pals show whole, with room on cream either side, on every iPhone
// down to the 320pt-wide SE. (His artboard ran them off both edges; on a phone that cut the pals in half.)
// RootView's LaunchHandoff draws this same image at this same size, so the app opens without a jump.
const launchArt = svgDoc('-4 -4 480 272', highFive('L')).replace('width="480" height="272"', 'width="272" height="154"');

// ---------- favicon: his single-face icon ("1024 copy": body, eyes, mouth, no limbs) ----------
write('favicon.svg', svgDoc('-3 -7.6 190 190', face('f')));

// ---------- OG card ----------
write('og-pals.svg', svgDoc('0 0 1200 630', `<rect width="1200" height="630" fill="${C.cream}"/><g transform="translate(${600 - 645 * 0.8} ${315 - 190 * 0.8}) scale(0.8)">${wordmark('o', { tagline: true })}</g>`));

// ---------- UI glyphs ----------
const exporter = path.join(HERE, 'sketch-export.mjs');
const fromSketch = (layer) => execFileSync('node', [exporter, SKETCH, '--layer', layer, '--flat'], { stdio: ['ignore', 'pipe', 'ignore'] }).toString();
// add-button: "1f - no friends" > Group > "add friends" (quarter circle "+", 172 x 172). Shadow dropped.
write('add-button.svg', fromSketch('3EE6CE15'));
// circle-plus: "contacts search on poopalz" > "add" (cream ring and "+", 76 x 75), on brown so it reads.
write('circle-plus.svg', fromSketch('D98EA5B7').replace('<defs>', `<defs></defs><circle cx="38.2" cy="37.5" r="37.5" fill="${C.brown}"/><defs>`));
// Stroke glyphs: one weight (2.4 on a 28 grid), round caps, his brown. Proportions from his 2016/2019 glyphs.
const glyph = (body) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 28 28" width="28" height="28"><g fill="none" stroke="${C.brown}" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round">${body}</g></svg>\n`;
write('chevron.svg', glyph('<path d="M18.4 5.5 L9.6 14 L18.4 22.5"/>')); // his "Chevron": 20.3 x 36.1, about half as wide as tall
write('close.svg', glyph('<path d="M7 7 L21 21 M21 7 L7 21"/>')); // his 2016 "XButton"
write('magnifier.svg', glyph('<circle cx="12" cy="12" r="7.2"/><path d="M17.3 17.3 L23 23"/>')); // his 2016 "Magnifying Glass"
// circle-hands: his 2016 "Circle + Hands" (quarter "+" with a hand pointing down and one pointing at it).
// The emoji hands were Apple's; here they are his pal's own arm and hand ("Path-6" + "Path-16").
const addBtn = fromSketch('3EE6CE15').replace(/^[\s\S]*?<defs>/, '').replace(/<\/svg>\s*$/, '');
const [addDefs, addBody] = addBtn.split('</defs>');
const armOnly = grab(80, 83).replace(/LIMB/g, C.limb).replace(/<g[^>]*>/, '<g>');
write('circle-hands.svg', `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 300" width="300" height="300">\n<defs>${addDefs}</defs>\n` +
  `<g transform="translate(0 128)">${addBody}</g>` +
  // hand from above, pointing down at the button (his arm turned 180 degrees, scaled 1.5)
  `<g fill="${C.limb}" transform="translate(38 -40) scale(1.5) rotate(180 23 52.5)">${armOnly}</g>` +
  // hand from the right, pointing left at the button (his arm turned -90 degrees, scaled 1.5)
  `<g fill="${C.limb}" transform="translate(232 150) scale(1.5) rotate(-90 23 52.5)">${armOnly}</g>\n</svg>\n`);

// ---------- wheel ring: 13 slices in PooType order, clockwise, first centred at the top ----------
{
  const R = 346.4, r = 197, cx = 350, cy = 350, gap = 3; // his 2019 ring: 693 across, inner radius 197
  const n = WHEEL.length, step = (2 * Math.PI) / n;
  const P = (rad, a) => [cx + rad * Math.sin(a), cy - rad * Math.cos(a)].map((v) => +v.toFixed(2));
  const slices = WHEEL.map((col, i) => {
    const a0 = (i - 0.5) * step, a1 = (i + 0.5) * step;
    const go = gap / R, gi = gap / r; // constant-width gaps
    const [x0, y0] = P(R, a0 + go), [x1, y1] = P(R, a1 - go), [x2, y2] = P(r, a1 - gi), [x3, y3] = P(r, a0 + gi);
    return `<path data-type="${POO_TYPES[i]}" d="M${x0} ${y0} A${R} ${R} 0 0 1 ${x1} ${y1} L${x2} ${y2} A${r} ${r} 0 0 0 ${x3} ${y3} Z" fill="${col}"/>`;
  }).join('\n');
  write('wheel-ring.svg', `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 700 700" width="700" height="700">\n${slices}\n</svg>\n`);
}

// ---------- palette.json ----------
const palette = {
  source: 'Pulled from Ari\'s files: "PooPalz logo.svg" (2016) and "PooPalz (re)design.sketch" (2019). Layer paths are page / artboard / layer.',
  cream: { hex: C.cream, from: 'Logo / 1024 copy 2 / icon / Mask; iPhone Mockups / every artboard / bg' },
  sand: { hex: C.sand, from: 'iPhone Mockups / 2a - welcome back copy 9 / Rectangle 685 (segmented control track)' },
  brown: { hex: C.brown, from: 'iPhone Mockups / Top Bar / Rectangle 631; PooPalz logo.svg letters (#71421D)' },
  cocoa: { hex: C.cocoa, from: 'iPhone Mockups / 2a - welcome back copy / 8 burrito / Rectangle 138' },
  caramel: { hex: C.caramel, from: 'Logo / 1024 copy 2 / poop 1 / logo / body (gradient, top stop)' },
  bodyDark: { hex: C.bodyDark, from: 'Logo / 1024 copy 2 / poop 1 / logo / body (gradient, 72% stop)' },
  bodyLow: { hex: C.bodyLow, from: 'Logo / 1024 copy 2 / poop 1 / logo / body (gradient, 87% stop)' },
  limb: { hex: C.limb, from: 'PooPalz logo.svg apendages / armhand (#000000), warmed to near-black' },
  rows: [
    { name: 'Row1', hex: C.rows[0], from: 'iPhone Mockups / 1g - add friends / poopalz user 1 / Rectangle 138 (green)' },
    { name: 'Row2', hex: C.rows[1], from: 'iPhone Mockups / 1g - add friends / poopalz user 2 / Rectangle 138 (sage)' },
    { name: 'Row3', hex: C.rows[2], from: 'iPhone Mockups / 1g - add friends / poopalz user 3 / Rectangle 138 (teal)' },
    { name: 'Row4', hex: C.rows[3], from: 'iPhone Mockups / 1g - add friends / invite user 1 / Rectangle 138 (charcoal olive)' },
    { name: 'Row5', hex: C.rows[4], from: 'iPhone Mockups / 1g - add friends / invite user 2 / Rectangle 138 (mustard olive)' },
  ],
  wheelCentre: { hex: C.wheelCentre, from: 'iPhone Mockups / 2a - welcome back copy 7 / wheel / Spinner / Oval 161' },
  wheel2019: { from: 'iPhone Mockups / 2a - welcome back copy 7 / wheel / Segments circle / 1..12', hex: WHEEL_2019 },
  wheelOrder: POO_TYPES,
  wheel: WHEEL,
  wheelNote: 'His 2019 wheel has 12 slices; PooType has 13 (as his 2016 wheel did). wheel[] resamples his 12-step ramp to 13; first and last are his exact colours.',
};
fs.writeFileSync(path.join(ROOT, 'palette.json'), JSON.stringify(palette, null, 2) + '\n');
console.log('palette.json');

// ---------- asset catalog ----------
if (process.argv.includes('--catalog')) {
  const XC = path.join(REPO, 'Poopalz/Resources/Assets.xcassets');
  const imageset = (name, svgText) => {
    const dir = path.join(XC, name + '.imageset');
    fs.rmSync(dir, { recursive: true, force: true });
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(path.join(dir, name + '.svg'), svgText);
    fs.writeFileSync(path.join(dir, 'Contents.json'), JSON.stringify({ images: [{ filename: name + '.svg', idiom: 'universal' }], info: { author: 'xcode', version: 1 }, properties: { 'preserves-vector-representation': true } }) + '\n');
  };
  const rd = (f) => fs.readFileSync(path.join(OUT, f), 'utf8');
  imageset('PalWave', rd('pal-wave.svg'));
  imageset('PalsHighFive', rd('pals-high-five.svg'));
  imageset('PalSleepy', rd('pal-sleepy.svg'));
  imageset('PalCheer', rd('pal-cheer.svg'));
  imageset('LaunchArt', launchArt);
  imageset('Wordmark', rd('wordmark.svg'));
  const colorset = (name, hex) => {
    const dir = path.join(XC, name + '.colorset');
    fs.mkdirSync(dir, { recursive: true });
    const [r, g, b] = [1, 3, 5].map((i) => (parseInt(hex.slice(i, i + 2), 16) / 255).toFixed(3));
    fs.writeFileSync(path.join(dir, 'Contents.json'), JSON.stringify({ colors: [{ color: { 'color-space': 'srgb', components: { red: r, green: g, blue: b, alpha: '1.000' } }, idiom: 'universal' }], info: { author: 'xcode', version: 1 } }) + '\n');
  };
  colorset('AccentColor', C.brown);
  colorset('LaunchBackground', C.cream);
  colorset('Cream', C.cream);
  colorset('Cocoa', C.cocoa);
  colorset('Caramel', C.caramel);
  C.rows.forEach((h, i) => colorset('Row' + (i + 1), h));
  colorset('WheelCentre', C.wheelCentre);
  const icon = path.join(ROOT, 'png/AppIcon-1024.png');
  if (fs.existsSync(icon)) fs.copyFileSync(icon, path.join(XC, 'AppIcon.appiconset/icon-1024.png'));
  else console.warn('png/AppIcon-1024.png missing: run render.mjs first, then --catalog again');
  console.log('asset catalog updated');
}
