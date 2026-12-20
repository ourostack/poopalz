#!/usr/bin/env node
// sketch-export.mjs: turn layers of a Sketch (v43+ JSON) file into SVG, with no Sketch app and no network.
//
//   node sketch-export.mjs <file.sketch | unzipped-dir> --list [--page NAME] [--depth N]
//   node sketch-export.mjs <file.sketch | unzipped-dir> --page NAME --layer NAME|ID-PREFIX [--out out.svg]
//        [--hide "name,name"] [--background] [--flat]
//
// Handles: groups, artboards, symbol instances, shapePath / rectangle / oval / triangle / star / polygon,
// shapeGroup with boolean ops (union as one path; subtract / intersect / difference via SVG masks),
// solid and linear / radial gradient fills, centre / inside / outside borders, outer and inner shadows
// (approximate: spread is ignored), layer and fill opacity, flips, rotation and clipping masks.
// Skips: text layers (logged), bitmaps (logged, never embedded), blurs.

import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';

const args = process.argv.slice(2);
const src = args[0];
const opt = (k, d) => { const i = args.indexOf(k); return i > 0 ? args[i + 1] : d; };
const has = (k) => args.includes(k);
const warn = (m) => process.stderr.write(m + '\n');
const FLAT = args.includes('--flat'); // drop outer and inner shadows

function readEntry(name) {
  if (fs.statSync(src).isDirectory()) return fs.readFileSync(path.join(src, name), 'utf8');
  return execFileSync('unzip', ['-p', src, name], { maxBuffer: 1 << 30 }).toString('utf8');
}
const doc = JSON.parse(readEntry('document.json'));
// Pages missing from an unzipped copy (for example pages left out on purpose) are skipped.
const pages = doc.pages.flatMap((ref) => { try { return [JSON.parse(readEntry(ref._ref + '.json'))]; } catch { warn(`page ${ref._ref} not found, skipped`); return []; } });
const symbols = new Map();
for (const p of pages) walkAll(p, (l) => { if (l._class === 'symbolMaster') symbols.set(l.symbolID, l); });
for (const fs_ of doc.foreignSymbols || []) symbols.set(fs_.symbolMaster.symbolID, fs_.symbolMaster);
function walkAll(l, fn) { fn(l); (l.layers || []).forEach((c) => walkAll(c, fn)); }


// ---------- list mode ----------
if (has('--list')) {
  const depth = +opt('--depth', 2);
  for (const p of pages) {
    if (opt('--page') && p.name !== opt('--page')) continue;
    (function w(l, d) {
      if (d > depth) return;
      const f = l.frame ? `${r1(l.frame.x)},${r1(l.frame.y)} ${r1(l.frame.width)}x${r1(l.frame.height)}` : '';
      const fills = (l.style?.fills || []).filter((x) => x.isEnabled).map((x) => (x.fillType === 0 ? hex(x.color) : x.fillType === 1 ? 'gradient' : 'image')).join(',');
      console.log(`${'  '.repeat(d)}${l._class} "${l.name}" ${f} ${fills} ${l.isVisible === false ? '(hidden) ' : ''}${(l.do_objectID || '').slice(0, 8)}`);
      (l.layers || []).forEach((c) => w(c, d + 1));
    })(p, 0);
  }
  process.exit(0);
}

// ---------- helpers ----------
function r1(v) { return Math.round(v * 10) / 10; }
function n(v) { return +(+v).toFixed(3); }
function hex(c) { const h = (v) => Math.round(Math.max(0, Math.min(1, v)) * 255).toString(16).padStart(2, '0'); return '#' + h(c.red) + h(c.green) + h(c.blue); }
function pt(s) { const m = /\{\s*([-\d.e]+)\s*,\s*([-\d.e]+)\s*\}/.exec(s); return [+m[1], +m[2]]; }
const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
let uid = 0;
const id = (p) => `${p}${++uid}`;
const defs = [];

// 2D affine: [a,b,c,d,e,f]
const I = [1, 0, 0, 1, 0, 0];
function mul(m1, m2) { return [m1[0] * m2[0] + m1[2] * m2[1], m1[1] * m2[0] + m1[3] * m2[1], m1[0] * m2[2] + m1[2] * m2[3], m1[1] * m2[2] + m1[3] * m2[3], m1[0] * m2[4] + m1[2] * m2[5] + m1[4], m1[1] * m2[4] + m1[3] * m2[5] + m1[5]]; }
function ap(m, [x, y]) { return [m[0] * x + m[2] * y + m[4], m[1] * x + m[3] * y + m[5]]; }
function layerMatrix(l) {
  const { x, y, width: w, height: h } = l.frame;
  let m = [1, 0, 0, 1, x, y];
  const rot = l.rotation || 0, fh = l.isFlippedHorizontal, fv = l.isFlippedVertical;
  if (rot || fh || fv) {
    m = mul(m, [1, 0, 0, 1, w / 2, h / 2]);
    if (fh || fv) m = mul(m, [fh ? -1 : 1, 0, 0, fv ? -1 : 1, 0, 0]);
    if (rot) { const a = (-rot * Math.PI) / 180; m = mul(m, [Math.cos(a), Math.sin(a), -Math.sin(a), Math.cos(a), 0, 0]); }
    m = mul(m, [1, 0, 0, 1, -w / 2, -h / 2]);
  }
  return m;
}
const mstr = (m) => `matrix(${m.map(n).join(' ')})`;

// Path data for a shape layer, in the coordinates given by matrix m (applied to layer-local coords).
function shapeD(l, m = I) {
  const { width: w, height: h } = l.frame;
  const P = (s) => ap(m, ((q) => [q[0] * w, q[1] * h])(pt(s)));
  const pts = l.points || l.path?.points;
  if (!pts || !pts.length) return '';
  const closed = l.isClosed ?? l.path?.isClosed ?? true;
  // rounded rectangle corners
  const radii = pts.map((p) => p.cornerRadius || 0);
  if (l._class === 'rectangle' && (l.fixedRadius || radii.some((r) => r > 0))) {
    const r = Math.min(Math.max(l.fixedRadius || 0, ...radii), w / 2, h / 2);
    const k = 0.5523 * r;
    const c = [[r, 0], [w - r, 0], [w - r + k, 0, w, r - k, w, r], [w, h - r], [w, h - r + k, w - r + k, h, w - r, h], [r, h], [r - k, h, 0, h - r + k, 0, h - r], [0, r], [0, r - k, r - k, 0, r, 0]];
    const T = (x, y) => ap(m, [x, y]).map(n).join(' ');
    return `M${T(...c[0])} L${T(...c[1])} C${T(c[2][0], c[2][1])} ${T(c[2][2], c[2][3])} ${T(c[2][4], c[2][5])} L${T(...c[3])} C${T(c[4][0], c[4][1])} ${T(c[4][2], c[4][3])} ${T(c[4][4], c[4][5])} L${T(...c[5])} C${T(c[6][0], c[6][1])} ${T(c[6][2], c[6][3])} ${T(c[6][4], c[6][5])} L${T(...c[7])} C${T(c[8][0], c[8][1])} ${T(c[8][2], c[8][3])} ${T(c[8][4], c[8][5])} Z`;
  }
  let d = `M${P(pts[0].point).map(n).join(' ')}`;
  const seg = (a, b) => {
    const from = a.hasCurveFrom === false ? a.point : a.curveFrom;
    const to = b.hasCurveTo === false ? b.point : b.curveTo;
    if (a.hasCurveFrom === false && b.hasCurveTo === false) return ` L${P(b.point).map(n).join(' ')}`;
    return ` C${P(from).map(n).join(' ')} ${P(to).map(n).join(' ')} ${P(b.point).map(n).join(' ')}`;
  };
  for (let i = 1; i < pts.length; i++) d += seg(pts[i - 1], pts[i]);
  if (closed) d += seg(pts[pts.length - 1], pts[0]) + ' Z';
  return d;
}

const SHAPES = new Set(['shapePath', 'rectangle', 'oval', 'triangle', 'star', 'polygon']);

// Gradient defs; w/h is the size of the layer the gradient is normalized to.
function paint(f, w, h) {
  if (f.fillType === 0 || !f.gradient) return { fill: hex(f.color), op: (f.color?.alpha ?? 1) * (f.contextSettings?.opacity ?? 1) };
  const g = f.gradient, gid = id('g');
  const stops = [...g.stops].sort((a, b) => a.position - b.position).map((s) => `<stop offset="${n(s.position)}" stop-color="${hex(s.color)}"${s.color.alpha < 1 ? ` stop-opacity="${n(s.color.alpha)}"` : ''}/>`).join('');
  const [fx, fy] = pt(g.from), [tx, ty] = pt(g.to);
  if (g.gradientType === 0) {
    defs.push(`<linearGradient id="${gid}" gradientUnits="userSpaceOnUse" x1="${n(fx * w)}" y1="${n(fy * h)}" x2="${n(tx * w)}" y2="${n(ty * h)}">${stops}</linearGradient>`);
  } else {
    const len = Math.hypot(tx - fx, ty - fy) || 1;
    const ang = (Math.atan2(ty - fy, tx - fx) * 180) / Math.PI;
    const e = g.elipseLength || 1;
    defs.push(`<radialGradient id="${gid}" gradientUnits="userSpaceOnUse" cx="0" cy="0" r="${n(len)}" gradientTransform="matrix(${n(w)} 0 0 ${n(h)} 0 0) translate(${n(fx)} ${n(fy)}) rotate(${n(ang)}) scale(1 ${n(e)})">${stops}</radialGradient>`);
  }
  return { fill: `url(#${gid})`, op: f.contextSettings?.opacity ?? 1 };
}

function shadowFilter(shadows, inner) {
  const fid = id(inner ? 'is' : 'ds');
  const parts = shadows.map((s, i) => {
    const col = hex(s.color), a = n(s.color.alpha * (s.contextSettings?.opacity ?? 1)), sd = n(s.blurRadius / 2);
    if (!inner) return `<feGaussianBlur in="SourceAlpha" stdDeviation="${sd}"/><feOffset dx="${n(s.offsetX)}" dy="${n(s.offsetY)}" result="o${i}"/><feFlood flood-color="${col}" flood-opacity="${a}"/><feComposite in2="o${i}" operator="in" result="s${i}"/>`;
    return `<feGaussianBlur in="SourceAlpha" stdDeviation="${sd}"/><feOffset dx="${n(s.offsetX)}" dy="${n(s.offsetY)}" result="o${i}"/><feComposite in="SourceAlpha" in2="o${i}" operator="arithmetic" k2="-1" k3="1" result="c${i}"/><feFlood flood-color="${col}" flood-opacity="${a}"/><feComposite in2="c${i}" operator="in" result="s${i}"/>`;
  }).join('');
  const merge = inner ? `<feMerge><feMergeNode in="SourceGraphic"/>${shadows.map((_, i) => `<feMergeNode in="s${i}"/>`).join('')}</feMerge>` : `<feMerge>${shadows.map((_, i) => `<feMergeNode in="s${i}"/>`).join('')}<feMergeNode in="SourceGraphic"/></feMerge>`;
  defs.push(`<filter id="${fid}" x="-50%" y="-50%" width="200%" height="200%" color-interpolation-filters="sRGB">${parts}${merge}</filter>`);
  return `url(#${fid})`;
}

// Render a styled outline (d in local coords of a w x h layer).
function styled(d, style, w, h, extra = '') {
  const st = style || {};
  const rule = st.windingRule === 0 ? 'nonzero' : 'evenodd';
  let out = '';
  const fills = (st.fills || []).filter((f) => f.isEnabled);
  for (const f of fills) {
    if (f.fillType === 4 || f.fillType === 5) { warn('skip: image/pattern fill'); continue; }
    const p = paint(f, w, h);
    out += `<path d="${d}" fill="${p.fill}"${p.op < 1 ? ` fill-opacity="${n(p.op)}"` : ''} fill-rule="${rule}"/>`;
  }
  const inner = FLAT ? [] : (st.innerShadows || []).filter((s) => s.isEnabled);
  if (inner.length) {
    out = `<g filter="${shadowFilter(inner, true)}">${out || `<path d="${d}" fill="#000" fill-opacity="0.001"/>`}</g>`;
  }
  for (const b of (st.borders || []).filter((b) => b.isEnabled)) {
    if (b.fillType === 4) continue;
    const p = paint(b, w, h);
    const bo = st.borderOptions || {};
    const cap = ['butt', 'round', 'square'][bo.lineCapStyle || 0], join = ['miter', 'round', 'bevel'][bo.lineJoinStyle || 0];
    const dash = (bo.dashPattern || []).length ? ` stroke-dasharray="${bo.dashPattern.join(' ')}"` : '';
    const sAttrs = `fill="none" stroke="${p.fill}"${p.op < 1 ? ` stroke-opacity="${n(p.op)}"` : ''} stroke-linecap="${cap}" stroke-linejoin="${join}"${dash}`;
    if (b.position === 1) { // inside
      const cid = id('ci'); defs.push(`<clipPath id="${cid}"><path d="${d}" clip-rule="${rule}"/></clipPath>`);
      out += `<path d="${d}" ${sAttrs} stroke-width="${n(b.thickness * 2)}" clip-path="url(#${cid})"/>`;
    } else if (b.position === 2) { // outside
      const mid = id('mo'); defs.push(`<mask id="${mid}" maskUnits="userSpaceOnUse" x="-1e5" y="-1e5" width="2e5" height="2e5"><rect x="-1e5" y="-1e5" width="2e5" height="2e5" fill="#fff"/><path d="${d}" fill="#000" fill-rule="${rule}"/></mask>`);
      out += `<path d="${d}" ${sAttrs} stroke-width="${n(b.thickness * 2)}" mask="url(#${mid})"/>`;
    } else out += `<path d="${d}" ${sAttrs} stroke-width="${n(b.thickness)}"/>`;
  }
  const outer = FLAT ? [] : (st.shadows || []).filter((s) => s.isEnabled);
  if (outer.length) out = `<g filter="${shadowFilter(outer, false)}">${out}</g>`;
  return out;
}

function opacityAttr(l) { const o = l.style?.contextSettings?.opacity; return o != null && o < 1 ? ` opacity="${n(o)}"` : ''; }

function render(l, hide) {
  if (l.isVisible === false) return '';
  if (hide.has(l.name)) return '';
  const tag = ` data-name="${esc(l.name)}"`;
  if (l._class === 'text') { warn(`skip text layer "${l.name}"`); return ''; }
  if (l._class === 'bitmap') { warn(`skip bitmap "${l.name}" (never embedded)`); return ''; }
  if (l._class === 'slice' || l._class === 'MSImmutableHotspotLayer') return '';
  const m = layerMatrix(l);
  const { width: w, height: h } = l.frame;
  if (l._class === 'symbolInstance') {
    const master = symbols.get(l.symbolID);
    if (!master) { warn(`missing symbol for "${l.name}"`); return ''; }
    const sx = w / master.frame.width, sy = h / master.frame.height;
    return `<g transform="${mstr(m)} scale(${n(sx)} ${n(sy)})"${opacityAttr(l)}${tag}>${children(master, hide)}</g>`;
  }
  if (SHAPES.has(l._class)) return `<g transform="${mstr(m)}"${opacityAttr(l)}${tag}>${styled(shapeD(l), l.style, w, h)}</g>`;
  if (l._class === 'shapeGroup') return `<g transform="${mstr(m)}"${opacityAttr(l)}${tag}>${shapeGroup(l, hide)}</g>`;
  if (l.layers) {
    let body = children(l, hide);
    if (l._class === 'artboard' && l.hasBackgroundColor && has('--background')) body = `<rect width="${n(w)}" height="${n(h)}" fill="${hex(l.backgroundColor)}"/>` + body;
    const outer = FLAT ? [] : (l.style?.shadows || []).filter((s) => s.isEnabled);
    if (outer.length && l._class === 'group') body = `<g filter="${shadowFilter(outer, false)}">${body}</g>`;
    return `<g transform="${mstr(m)}"${opacityAttr(l)}${tag}>${body}</g>`;
  }
  warn(`skip ${l._class} "${l.name}"`);
  return '';
}

// Children with clipping-mask chains.
function children(l, hide) {
  let out = '', clip = null, clipped = '';
  const flush = () => { if (clip) { out += `<g clip-path="url(#${clip})">${clipped}</g>`; clip = null; clipped = ''; } };
  for (const c of l.layers || []) {
    if (c.shouldBreakMaskChain) flush();
    if (c.hasClippingMask && c.isVisible !== false) {
      flush();
      const cid = id('cm');
      const dd = outlineOf(c, I);
      defs.push(`<clipPath id="${cid}"><path d="${dd}"/></clipPath>`);
      clip = cid;
      clipped = render(c, hide);
      continue;
    }
    if (clip) clipped += render(c, hide); else out += render(c, hide);
  }
  flush();
  return out;
}

// Outline of a shape-like layer in parent coords (for clip masks and booleans).
function outlineOf(l, m) {
  const mm = mul(m, layerMatrix(l));
  if (SHAPES.has(l._class)) return shapeD(l, mm);
  if (l.layers) return l.layers.filter((c) => c.isVisible !== false).map((c) => outlineOf(c, mm)).join(' ');
  return '';
}

function shapeGroup(l, hide) {
  const { width: w, height: h } = l.frame;
  const kids = (l.layers || []).filter((c) => c.isVisible !== false && !hide.has(c.name));
  const ops = kids.map((c, i) => (i === 0 ? 0 : c.booleanOperation ?? -1));
  if (ops.every((o) => o <= 0)) {
    const d = kids.map((c) => outlineOf(c, I)).join(' ');
    return styled(d, l.style, w, h);
  }
  // Sequential boolean via masks.
  const BIG = `x="-1e5" y="-1e5" width="2e5" height="2e5"`;
  let prev = null;
  kids.forEach((c, i) => {
    const d = outlineOf(c, I);
    const mid = id('bm');
    const prevRect = prev ? `<rect ${BIG} fill="#fff" mask="url(#${prev})"/>` : '';
    const op = ops[i];
    let body;
    if (i === 0) body = `<path d="${d}" fill="#fff"/>`;
    else if (op === 1 || op === 3) body = `${prevRect}<path d="${d}" fill="#000"/>`; // subtract (difference approximated)
    else if (op === 2) body = `<path d="${d}" fill="#fff" mask="url(#${prev})"/>`; // intersect
    else body = `${prevRect}<path d="${d}" fill="#fff"/>`; // union
    defs.push(`<mask id="${mid}" maskUnits="userSpaceOnUse" ${BIG}>${body}</mask>`);
    prev = mid;
  });
  const all = kids.map((c) => outlineOf(c, I)).join(' ');
  const st = { ...l.style, windingRule: 0, borders: [] };
  // Borders on a boolean group: stroke every operand's outline (approximation).
  const strokes = styled(all, { ...l.style, fills: [], shadows: [], innerShadows: [] }, w, h);
  return `<g mask="url(#${prev})">${styled(all, st, w, h)}</g>${strokes}`;
}

// ---------- export mode ----------
const pageName = opt('--page'), want = opt('--layer');
if (!want) { console.error('need --layer (or --list)'); process.exit(2); }
let target = null;
for (const p of pages) {
  if (pageName && p.name !== pageName) continue;
  walkAll(p, (l) => { if (!target && (l.name === want || (l.do_objectID || '').startsWith(want))) target = l; });
}
if (!target) { console.error(`layer not found: ${want}`); process.exit(1); }
const hide = new Set((opt('--hide', '') || '').split(',').filter(Boolean));
const W = target.frame.width, H = target.frame.height;
// Render the target at the origin (drop its own x/y, keep its rotation/flip).
const saved = { x: target.frame.x, y: target.frame.y };
target.frame = { ...target.frame, x: 0, y: 0 };
const body = render(target, hide);
target.frame = { ...target.frame, ...saved };
const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${n(W)} ${n(H)}" width="${n(W)}" height="${n(H)}">\n<defs>${defs.join('\n')}</defs>\n${body}\n</svg>\n`;
const out = opt('--out');
if (out) fs.writeFileSync(out, svg); else process.stdout.write(svg);
