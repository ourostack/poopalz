// The picture in an invite's link preview: two pals high-fiving, and who saved you a seat. Drawn as SVG, sent as PNG.
import { initWasm, Resvg } from "@resvg/resvg-wasm";
import wasm from "@resvg/resvg-wasm/index_bg.wasm";
import font from "./figtree-800.ttf";
import { cardLines } from "./invite-words.js";

let ready;
const escape = (s) => s.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const line = (words, y, size, fill) => {
  // Heavy Figtree runs about 0.58 of its size per letter; a long name shrinks to fit the card.
  const fit = Math.min(size, Math.floor(1080 / (words.length * 0.58)));
  return `<text x="600" y="${y}" font-family="Figtree" font-weight="800" font-size="${fit}" fill="${fill}" text-anchor="middle">${escape(words)}</text>`;
};

export async function card(from, pals) {
  await (ready ??= initWasm(wasm));
  const [title, words] = cardLines(from);
  const art = pals.replace("<svg ", '<svg x="295" y="48" ').replace(/width="480" height="272"/, 'width="610" height="346"');
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="1200" height="630"><rect width="1200" height="630" fill="#fcf5eb"/>${art}${line(title, 500, 84, "#441400")}${line(words, 566, 38, "#74421e")}</svg>`;
  return new Resvg(svg, { font: { fontBuffers: [new Uint8Array(font)], defaultFontFamily: "Figtree" } }).render().asPng();
}
