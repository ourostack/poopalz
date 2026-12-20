// The Poopalz pals, drawn in code so every pose stays on-model.
// Two original characters: Dot (deep cocoa, taller, curl flips right) and Bean (caramel, rounder, curl flips left).
// Local frame: x = 0 is the pal's centre, y = 0 is the bottom of the body; feet sit near y = +34.

export const C = {
  cream: "#FFF4E2",
  creamDeep: "#F8E6C8",
  cocoa: "#3A2216",
  brown: "#7A4726",
  caramel: "#E0A15A",
  sunny: "#FFC94A",
  blush: "#F2917A",
  sage: "#6F8F68",
};

export const PALS = {
  dot: { body: "#7A4726", shade: "#5A3219", light: "#A86B3F", rx: 82, ry: 38, mx: 58, my: 36, curl: 1 },
  bean: { body: "#A0602E", shade: "#7D4520", light: "#CC8E57", rx: 86, ry: 40, mx: 62, my: 32, curl: -1 },
};

const r = (n) => Math.round(n * 10) / 10;

function hand(x, y, angle, open, ink) {
  // A little mitten: palm plus three short fingers fanned along the arm direction.
  const parts = [`<circle cx="${r(x)}" cy="${r(y)}" r="7.5" fill="${ink}"/>`];
  if (open) {
    for (const d of [-0.55, 0, 0.55]) {
      const a = angle + d;
      const x2 = x + Math.cos(a) * 15, y2 = y + Math.sin(a) * 15;
      parts.push(`<line x1="${r(x)}" y1="${r(y)}" x2="${r(x2)}" y2="${r(y2)}" stroke="${ink}" stroke-width="4.5" stroke-linecap="round"/>`);
    }
  }
  return parts.join("");
}

function arm(sx, sy, hx, hy, bend, open, ink) {
  // Shoulder to hand with a soft elbow; bend pushes the control point sideways.
  const mx = (sx + hx) / 2, my = (sy + hy) / 2;
  const dx = hx - sx, dy = hy - sy, len = Math.hypot(dx, dy) || 1;
  const cx = mx + (-dy / len) * bend, cy = my + (dx / len) * bend;
  const angle = Math.atan2(hy - cy, hx - cx);
  return `<path d="M${r(sx)} ${r(sy)} Q${r(cx)} ${r(cy)} ${r(hx)} ${r(hy)}" fill="none" stroke="${ink}" stroke-width="6.5" stroke-linecap="round"/>` +
    hand(hx, hy, angle, open, ink);
}

function eyes(kind, ink) {
  const L = -24, R = 24, Y = -64;
  if (kind === "happy") {
    return [L, R].map((x) => `<path d="M${x - 9} ${Y + 3} Q${x} ${Y - 9} ${x + 9} ${Y + 3}" fill="none" stroke="${ink}" stroke-width="5" stroke-linecap="round"/>`).join("");
  }
  if (kind === "closed") {
    return [L, R].map((x) => `<path d="M${x - 9} ${Y - 1} Q${x} ${Y + 8} ${x + 9} ${Y - 1}" fill="none" stroke="${ink}" stroke-width="4.5" stroke-linecap="round"/>`).join("");
  }
  if (kind === "wink") {
    return `<ellipse cx="${L}" cy="${Y}" rx="7.5" ry="10" fill="${ink}"/><circle cx="${L - 2.5}" cy="${Y - 4}" r="2.8" fill="#fff"/>` +
      `<path d="M${R - 9} ${Y + 3} Q${R} ${Y - 9} ${R + 9} ${Y + 3}" fill="none" stroke="${ink}" stroke-width="5" stroke-linecap="round"/>`;
  }
  return [L, R].map((x) => `<ellipse cx="${x}" cy="${Y}" rx="7.5" ry="10" fill="${ink}"/><circle cx="${x - 2.5}" cy="${Y - 4}" r="2.8" fill="#fff"/>`).join("");
}

function mouth(kind, ink) {
  if (kind === "open") {
    return `<path d="M-14 -44 Q0 -42 14 -44 Q12 -24 0 -24 Q-12 -24 -14 -44 Z" fill="${ink}"/>` +
      `<path d="M-8 -29 Q0 -36 8 -29 Q4 -25 0 -25 Q-4 -25 -8 -29 Z" fill="${C.blush}"/>`;
  }
  if (kind === "o") return `<ellipse cx="0" cy="-38" rx="5" ry="6" fill="${ink}"/>`;
  if (kind === "grin") {
    return `<path d="M-15 -45 Q0 -40 15 -45 Q13 -30 0 -30 Q-13 -30 -15 -45 Z" fill="${ink}"/>` +
      `<path d="M-11 -43.5 Q0 -40 11 -43.5 L10 -40.5 Q0 -38 -10 -40.5 Z" fill="#fff"/>`;
  }
  return `<path d="M-11 -43 Q0 -32 11 -43" fill="none" stroke="${ink}" stroke-width="5" stroke-linecap="round"/>`;
}

/**
 * pal({ who, x, y, s, flip, eyes, mouth, arms: { left: [hx, hy, bend, open], right: [...] }, legs: "stand"|"sit"|"hop" })
 * Arm hand points are in local coordinates. "left" is the viewer's left before flipping.
 */
export function pal(o) {
  const p = PALS[o.who || "dot"];
  const ink = C.cocoa;
  const curl = p.curl;
  const s = o.s ?? 1;
  const flip = o.flip ? -1 : 1;
  const arms = o.arms || { left: [-104, -30, -10, false], right: [104, -30, 10, false] };
  const legs = o.legs || "stand";
  const out = [];
  out.push(`${o.cls ? `<g class="${o.cls}">` : ""}<g transform="translate(${o.x ?? 0} ${o.y ?? 0}) scale(${r(s * flip)} ${s})">`);
  // Arms go behind the body so shoulders tuck in.
  const sh = p.rx - 14;
  if (arms.left) out.push(arm(-sh, -44, arms.left[0], arms.left[1], arms.left[2] ?? 0, arms.left[3], ink));
  if (arms.right) out.push(arm(sh, -44, arms.right[0], arms.right[1], arms.right[2] ?? 0, arms.right[3], ink));
  // Legs.
  if (legs === "sit") {
    out.push(`<path d="M-30 -6 Q-40 10 -58 12" fill="none" stroke="${ink}" stroke-width="6.5" stroke-linecap="round"/><ellipse cx="-62" cy="11" rx="8" ry="11" fill="${ink}"/>`);
    out.push(`<path d="M30 -6 Q40 10 58 12" fill="none" stroke="${ink}" stroke-width="6.5" stroke-linecap="round"/><ellipse cx="62" cy="11" rx="8" ry="11" fill="${ink}"/>`);
  } else {
    const kick = legs === "hop" ? 8 : 0;
    out.push(`<path d="M-28 -4 Q-30 ${14 - kick} ${-32 - kick} ${30 - kick}" fill="none" stroke="${ink}" stroke-width="6.5" stroke-linecap="round"/><ellipse cx="${-38 - kick}" cy="${33 - kick}" rx="13" ry="6.5" fill="${ink}"/>`);
    out.push(`<path d="M28 -4 Q30 ${14 - kick} ${32 + kick} ${30 - kick}" fill="none" stroke="${ink}" stroke-width="6.5" stroke-linecap="round"/><ellipse cx="${38 + kick}" cy="${33 - kick}" rx="13" ry="6.5" fill="${ink}"/>`);
  }
  // Body: a wide base, a smaller top, and a single curl that flips to one side.
  const topY = -p.ry * 2 + 4 - p.my;
  out.push(`<g fill="${p.body}">`);
  out.push(`<ellipse cx="0" cy="${-p.ry}" rx="${p.rx}" ry="${p.ry}"/>`);
  out.push(`<ellipse cx="0" cy="${r(-p.ry * 2 + 4)}" rx="${p.mx}" ry="${p.my}"/>`);
  out.push(`</g>`);
  const midCy = -p.ry * 2 + 4;
  out.push(`<path d="M${2 * curl} ${r(topY + 18)} C${-8 * curl} ${r(topY - 22)} ${38 * curl} ${r(topY - 38)} ${44 * curl} ${r(topY - 12)} C${47 * curl} ${r(topY + 2)} ${32 * curl} ${r(topY + 8)} ${24 * curl} ${r(topY - 2)}" fill="none" stroke="${p.body}" stroke-width="20" stroke-linecap="round"/>`);
  out.push(`<path d="M${10 * curl} ${r(topY + 2)} C${12 * curl} ${r(topY - 14)} ${30 * curl} ${r(topY - 20)} ${36 * curl} ${r(topY - 8)}" fill="none" stroke="${p.shade}" stroke-width="3.5" stroke-linecap="round" opacity="0.8"/>`);
  // Seams: trace the top tier's lower outline at each side, where it sits on the base.
  for (const side of [-1, 1]) {
    const pts = [0.15, 0.4, 0.7].map((t) => [side * p.mx * Math.cos(t), midCy + p.my * Math.sin(t)]);
    out.push(`<path d="M${r(pts[0][0])} ${r(pts[0][1])} Q${r(pts[1][0] + side * 4)} ${r(pts[1][1] + 3)} ${r(pts[2][0])} ${r(pts[2][1])}" fill="none" stroke="${p.shade}" stroke-width="4" stroke-linecap="round"/>`);
  }
  out.push(`<path d="M${-p.mx + 14} ${r(topY + 26)} Q${-p.mx + 20} ${r(topY + 12)} ${-p.mx + 36} ${r(topY + 7)}" fill="none" stroke="${p.light}" stroke-width="6" stroke-linecap="round" opacity="0.7"/>`);
  // Face (never flipped, so the highlight stays top-left).
  out.push(`<g transform="scale(${flip} 1)">`);
  out.push(`<ellipse cx="-44" cy="-46" rx="11" ry="6.5" fill="${C.blush}" opacity="0.75"/><ellipse cx="44" cy="-46" rx="11" ry="6.5" fill="${C.blush}" opacity="0.75"/>`);
  out.push(eyes(o.eyes || "dot", ink));
  out.push(mouth(o.mouth || "smile", ink));
  out.push(`</g>`);
  if (o.extra) out.push(o.extra);
  out.push(o.cls ? `</g></g>` : `</g>`);
  return out.join("\n");
}

export function burst(x, y, s = 1, color = C.sunny) {
  const rays = [];
  for (let i = 0; i < 8; i++) {
    const a = (i / 8) * Math.PI * 2 - Math.PI / 2;
    const a1 = 16 * s, a2 = (i % 2 ? 28 : 36) * s;
    rays.push(`<line x1="${r(x + Math.cos(a) * a1)}" y1="${r(y + Math.sin(a) * a1)}" x2="${r(x + Math.cos(a) * a2)}" y2="${r(y + Math.sin(a) * a2)}" stroke="${color}" stroke-width="${r(6 * s)}" stroke-linecap="round"/>`);
  }
  return `<g class="burst">${rays.join("")}</g>`;
}

export function svg(w, h, body, { bg, title } = {}) {
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${w} ${h}" width="${w}" height="${h}"${title ? ` role="img" aria-label="${title}"` : ""}>\n` +
    (title ? `<title>${title}</title>\n` : "") +
    (bg ? `<rect width="${w}" height="${h}" fill="${bg}"/>\n` : "") + body + `\n</svg>\n`;
}

// ---- Poses -------------------------------------------------------------

export function palWave() {
  return svg(260, 280, pal({ who: "dot", x: 124, y: 232, eyes: "dot", mouth: "grin",
    arms: { left: [-100, -14, -12, false], right: [112, -150, -24, true] } }) +
    `<g stroke="${C.caramel}" stroke-width="5" stroke-linecap="round" fill="none"><path d="M226 46 q8 14 0 28"/><path d="M238 36 q14 22 0 46"/></g>`,
    { title: "A Poopalz pal waving" });
}

export function palsHighFive() {
  return svg(460, 300,
    burst(230, 46, 1.1) +
    pal({ who: "dot", cls: "pal-l", x: 128, y: 250, eyes: "dot", mouth: "grin",
      arms: { left: [-102, -16, -10, false], right: [96, -196, -26, true] } }) +
    pal({ who: "bean", cls: "pal-r", x: 332, y: 250, flip: true, eyes: "happy", mouth: "open",
      arms: { left: [-104, -14, 10, false], right: [96, -196, 26, true] } }),
    { title: "Two Poopalz pals high-fiving" });
}

export function palSleepy() {
  return svg(300, 260,
    pal({ who: "bean", x: 140, y: 220, eyes: "closed", mouth: "o", legs: "sit",
      arms: { left: [-60, -12, -16, false], right: [60, -12, 16, false] } }) +
    [[204, 84, 22], [236, 56, 16], [260, 34, 11]].map(([x, y, w]) =>
      `<path d="M${x} ${y} h${w} l${-w} ${w} h${w}" fill="none" stroke="${C.brown}" stroke-width="${r(w / 5)}" stroke-linecap="round" stroke-linejoin="round"/>`).join(""),
    { title: "A sleepy Poopalz pal" });
}

export function palCheer() {
  const confetti = [
    [40, 60, C.sunny, 20], [230, 44, C.blush, -30], [64, 130, C.sage, 50], [210, 120, C.caramel, 10],
    [140, 22, C.sage, -10], [24, 190, C.caramel, 30], [252, 180, C.sunny, -40],
  ].map(([x, y, c, a]) => `<rect x="${x}" y="${y}" width="14" height="7" rx="3" fill="${c}" transform="rotate(${a} ${x + 7} ${y + 3.5})"/>`).join("");
  return svg(280, 300, confetti +
    pal({ who: "dot", x: 140, y: 250, eyes: "happy", mouth: "open", legs: "hop",
      arms: { left: [-112, -158, 24, true], right: [112, -158, -24, true] } }),
    { title: "A Poopalz pal cheering" });
}

export function appIcon() {
  const rays = [];
  for (let i = 0; i < 16; i++) {
    const a0 = (i / 16) * Math.PI * 2, a1 = a0 + Math.PI / 16;
    const cx = 512, cy = 404, R = 1100;
    rays.push(`M${cx} ${cy} L${r(cx + Math.cos(a0) * R)} ${r(cy + Math.sin(a0) * R)} L${r(cx + Math.cos(a1) * R)} ${r(cy + Math.sin(a1) * R)} Z`);
  }
  return svg(1024, 1024,
    `<defs><radialGradient id="glow" cx="50%" cy="40%" r="70%"><stop offset="0" stop-color="#FFE7B0"/><stop offset="1" stop-color="${C.cream}"/></radialGradient></defs>` +
    `<rect width="1024" height="1024" fill="url(#glow)"/>` +
    `<path d="${rays.join("")}" fill="${C.creamDeep}" opacity="0.55"/>` +
    burst(512, 404, 3.2) +
    pal({ who: "dot", x: 282, y: 862, s: 2.6, eyes: "dot", mouth: "grin", arms: { left: [-84, 6, -8, false], right: [86, -168, -18, true] } }) +
    pal({ who: "bean", x: 742, y: 862, s: 2.6, flip: true, eyes: "happy", mouth: "open", arms: { left: [-84, 6, 8, false], right: [86, -168, 18, true] } }),
    { bg: C.cream });
}
