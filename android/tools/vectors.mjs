// Writes the iPhone app's art (its asset catalog's SVGs) as Android vector drawables, so both apps draw one source.
// Run after the art changes: node android/tools/vectors.mjs
import { readFileSync, writeFileSync } from "node:fs";

const here = new URL(".", import.meta.url).pathname;
const catalog = `${here}../../Poopalz/Resources/Assets.xcassets/`;
const out = `${here}../app/src/main/res/drawable/`;
const names = ["PoseStand", "PoseWave", "PoseCheer", "PoseSleepy", "PosePoint", "PoseSend", "PoseProud", "PoseOh", "PoseHighFive", "Wordmark", "LaunchArt"];

const n = (v) => String(Math.round(v * 1e4) / 1e4);
const attrsOf = (text) => Object.fromEntries([...text.matchAll(/([\w:-]+)="([^"]*)"/g)].map((m) => [m[1], m[2]]));

function parse(svg) {
  const root = { tag: "root", attrs: {}, children: [] };
  const stack = [root];
  for (const [, close, tag, attrs, self] of svg.matchAll(/<(\/?)([a-zA-Z]+)([^>]*?)(\/?)>/g)) {
    if (close) { stack.pop(); continue; }
    const node = { tag, attrs: attrsOf(attrs), children: [] };
    stack.at(-1).children.push(node);
    if (!self) stack.push(node);
  }
  return root.children[0];
}

/** One Android group per transform, since a group turns and scales in its own fixed order. */
function groups(transform = "") {
  return [...transform.matchAll(/(\w+)\(([^)]*)\)/g)].map(([, name, args]) => {
    const v = args.trim().split(/[\s,]+/).map(Number);
    if (name === "translate") return { translateX: v[0], translateY: v[1] ?? 0 };
    if (name === "scale") return { scaleX: v[0], scaleY: v[1] ?? v[0] };
    if (name === "rotate") return { rotation: v[0], pivotX: v[1] ?? 0, pivotY: v[2] ?? 0 };
    if (name === "matrix" && v[1] === 0 && v[2] === 0) return { scaleX: v[0], scaleY: v[3], translateX: v[4], translateY: v[5] };
    throw new Error(`No Android group for ${name}(${args})`);
  }).filter((g) => !(g.rotation === 0 || (g.translateX === 0 && g.translateY === 0 && g.scaleX === undefined) || (g.scaleX === 1 && g.scaleY === 1 && !g.translateX && !g.translateY)));
}

const point = (p, t) => { const u = 1 - t; return [0, 1].map((i) => u ** 3 * p[0][i] + 3 * u * u * t * p[1][i] + 3 * u * t * t * p[2][i] + t ** 3 * p[3][i]); };

/** A path's points, for its bounds and its dots. Knows the absolute M, L, H, V, C and Z the art uses. */
function points(d) {
  const all = [];
  let at = [0, 0];
  for (const [, op, args] of d.matchAll(/([a-zA-Z])([^a-zA-Z]*)/g)) {
    const v = (args.match(/-?\d*\.?\d+/g) ?? []).map(Number);
    if (op === "M" || op === "L") for (let i = 0; i < v.length; i += 2) all.push((at = [v[i], v[i + 1]]));
    else if (op === "H") all.push((at = [v[0], at[1]]));
    else if (op === "V") all.push((at = [at[0], v[0]]));
    else if (op === "C") for (let i = 0; i < v.length; i += 6) {
      const p = [at, [v[i], v[i + 1]], [v[i + 2], v[i + 3]], [v[i + 4], v[i + 5]]];
      for (let k = 1; k <= 200; k++) all.push(point(p, k / 200));
      at = p[3];
    } else if (op !== "Z") throw new Error(`Can't measure path command ${op}`);
  }
  return all;
}

function bounds(d) {
  const p = points(d);
  const [xs, ys] = [p.map((q) => q[0]), p.map((q) => q[1])];
  const [x, y] = [Math.min(...xs), Math.min(...ys)];
  return { x, y, w: Math.max(...xs) - x, h: Math.max(...ys) - y };
}

/** Android has no dashes: a dashed line of round dots is written out dot by dot. */
function dots(d, [on, off]) {
  let [along, next, last, path] = [0, 0, null, ""];
  for (const p of points(d)) {
    if (last) along += Math.hypot(p[0] - last[0], p[1] - last[1]);
    if (along >= next) { path += `M${n(p[0])},${n(p[1])}h0.01`; next += on + off; }
    last = p;
  }
  return path;
}

const argb = (hex) => `#FF${hex.slice(1).toUpperCase()}`;
const xml = (attrs) => Object.entries(attrs).filter(([, v]) => v !== undefined).map(([k, v]) => ` android:${k}="${typeof v === "number" ? n(v) : v}"`).join("");

function convert(svg) {
  const root = parse(svg);
  const defs = {};
  const collect = (node) => { if (node.attrs.id) defs[node.attrs.id] = node; node.children.forEach(collect); };
  collect(root);
  const find = (url) => defs[url.match(/#([^)]*)/)[1]];

  const gradient = (def, known) => {
    const a = def.attrs;
    const user = a.gradientUnits === "userSpaceOnUse";
    const box = user ? {} : known();
    const at = (v, start, size) => (user ? Number(v) : start + Number(v) * size);
    const items = def.children.map((s) => `<item android:color="${argb(s.attrs["stop-color"])}" android:offset="${s.attrs.offset}"/>`).join("");
    const shape = def.tag === "linearGradient"
      ? xml({ type: "linear", startX: at(a.x1, box.x, box.w), startY: at(a.y1, box.y, box.h), endX: at(a.x2, box.x, box.w), endY: at(a.y2, box.y, box.h) })
      : xml({ type: "radial", centerX: at(a.cx, box.x, box.w), centerY: at(a.cy, box.y, box.h), gradientRadius: Number(a.r) * box.w });
    return `<aapt:attr name="android:fillColor"><gradient${shape}>${items}</gradient></aapt:attr>`;
  };

  const path = (d, look, box = null) => {
    const paint = {};
    let fill = "";
    if (look.fill === undefined) paint.fillColor = "#FF000000";
    else if (look.fill.startsWith("url")) fill = gradient(find(look.fill), () => box ?? bounds(d));
    else if (look.fill !== "none") paint.fillColor = argb(look.fill);
    if (look.stroke && look.stroke !== "none") {
      Object.assign(paint, { strokeColor: argb(look.stroke), strokeWidth: Number(look["stroke-width"] ?? 1), strokeAlpha: look["stroke-opacity"], strokeLineCap: look["stroke-linecap"], strokeLineJoin: look["stroke-linejoin"] });
      if (look["stroke-dasharray"]) d = dots(d, look["stroke-dasharray"].split(" ").map(Number));
    }
    return `<path android:pathData="${d.replace(/\s*\n\s*/g, " ")}"${xml(paint)}${fill ? `>${fill}</path>` : "/>"}`;
  };

  const oval = (x, y, rx, ry) => `M${n(x - rx)},${n(y)}a${n(rx)},${n(ry)} 0 1,0 ${n(2 * rx)},0a${n(rx)},${n(ry)} 0 1,0 ${n(-2 * rx)},0z`;

  const draw = (node, inherited) => {
    if (node.tag === "defs") return "";
    const { transform, "clip-path": clip, ...own } = node.attrs;
    const look = { ...inherited, ...own };
    let body;
    if (node.tag === "ellipse") {
      const [x, y, rx, ry] = [own.cx, own.cy, own.rx, own.ry].map(Number);
      const box = { x: x - rx, y: y - ry, w: 2 * rx, h: 2 * ry };
      body = look.fill?.startsWith("url") && find(look.fill).tag === "radialGradient"
        // Android's radial gradients are round, so an oval one is a round one stretched.
        ? `<group${xml({ translateX: x, translateY: y, scaleX: rx, scaleY: ry })}>${path(oval(0, 0, 1, 1), look, { x: -1, y: -1, w: 2, h: 2 })}</group>`
        : path(oval(x, y, rx, ry), look, box);
    } else if (node.tag === "path") body = path(own.d, look);
    else body = node.children.map((child) => draw(child, look)).join("");
    if (clip) body = `<group><clip-path android:pathData="${find(clip).children[0].attrs.d}"/>${body}</group>`;
    return groups(transform).reduceRight((inside, group) => `<group${xml(group)}>${inside}</group>`, body);
  };

  const [x, y, w, h] = root.attrs.viewBox.split(" ").map(Number);
  const body = root.children.map((child) => draw(child, {})).join("\n");
  return `<?xml version="1.0" encoding="utf-8"?>\n<!-- Written by android/tools/vectors.mjs. Change the SVG, not this. -->\n<vector xmlns:android="http://schemas.android.com/apk/res/android" xmlns:aapt="http://schemas.android.com/aapt" android:width="${root.attrs.width}dp" android:height="${root.attrs.height}dp" android:viewportWidth="${n(w)}" android:viewportHeight="${n(h)}">\n<group android:translateX="${n(-x)}" android:translateY="${n(-y)}">\n${body}\n</group>\n</vector>\n`;
}

for (const name of names) {
  const file = name.replace(/(?<!^)([A-Z])/g, "_$1").toLowerCase();
  writeFileSync(`${out}${file}.xml`, convert(readFileSync(`${catalog}${name}.imageset/${name}.svg`, "utf8")));
}
