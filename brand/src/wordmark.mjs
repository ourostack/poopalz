// The PooPalz wordmark: Gluten 800 letters (outlined to paths) with the two pals as the O's.
import opentype from "opentype.js";
import { readFileSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { pal, burst, C } from "./pals.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const buf = readFileSync(join(here, "../fonts/Gluten-800.woff"));
const font = opentype.parse(buf.buffer.slice(buf.byteOffset, buf.byteOffset + buf.byteLength));

function word(text, x, y, size) {
  const path = font.getPath(text, x, y, size);
  return { d: path.toPathData(1), width: font.getAdvanceWidth(text, size) };
}

/** Returns { svg, width, height } with the wordmark in `ink`. */
export function wordmark({ ink = C.brown, size = 200, withBurst = true } = {}) {
  const base = size * 0.95;
  const P = word("P", 10, base, size);
  const s = size / 236;
  const slot = 172 * s; // width each pal takes
  const x1 = 10 + P.width + slot / 2 - 2 * s;
  const x2 = x1 + slot + 4 * s;
  const rest = word("Palz", x2 + slot / 2 + 6 * s, base, size);
  const width = Math.ceil(x2 + slot / 2 + 6 * s + rest.width + 14);
  const height = Math.ceil(base + 42 * s);
  const top = base - 6 * s;
  const reach = -132;
  const body =
    (withBurst ? burst((x1 + x2) / 2, top + (reach - 52) * s, s * 0.8) : "") +
    pal({ who: "dot", x: x1, y: top, s, eyes: "dot", mouth: "grin", arms: { left: null, right: [86, reach - 46, -14, true] } }) +
    pal({ who: "bean", x: x2, y: top, s, flip: true, eyes: "happy", mouth: "open", arms: { left: null, right: [86, reach - 46, 14, true] } }) +
    `<path d="${P.d}" fill="${ink}"/><path d="${rest.d}" fill="${ink}"/>`;
  return { body, width, height, top: Math.floor((top + (reach - 90) * s)) };
}

export function wordmarkSvg(opts = {}) {
  const w = wordmark(opts);
  const y0 = Math.min(0, w.top);
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 ${y0} ${w.width} ${w.height - y0}" width="${w.width}" height="${w.height - y0}" role="img" aria-label="PooPalz">\n<title>PooPalz</title>\n${w.body}\n</svg>\n`;
}
