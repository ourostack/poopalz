// Poopalz pal rig: Ari and Oren's pal as a posable puppet.
//
// Every shape is his: the body, rim, eyes, pupils, mouth, legs and hands are his path data from
// brand/original/svg/pal.svg (itself copied unchanged from "PooPalz logo.svg"). The rig only cuts the pal
// into parts and turns them around joints:
//
//   pal ─┬─ leg L, leg R           (rotate at the hip, under the body)
//        ├─ arm L, arm R           (rotate at the shoulder, behind the body)
//        │    └─ forearm           (rotates at the elbow)
//        │         └─ hand         (rotates at the wrist; can turn over)
//        └─ body ── face           (eyes + mouth, swapped per expression)
//
// His arm is one bent stick. Here it is two sticks of his width (upper arm and forearm) with round ends,
// so the elbow can bend either way; the hand on the end is his hand path.
//
// Works in Node (build.mjs writes the SVGs) and in the browser (the /brand playground imports this file).
// Output keeps to what the iOS asset catalog (CoreSVG) draws: no filters, masks, <use>, CSS, text or bitmaps.

export const INK = "#1f140c"; // his limb black, warmed
export const BROWN = "#71421d";
export const CREAM = "#fcf5eb";

const BODY_D = "M63.059691,31.1803943 C64.0953071,25.5431738 69.9563177,17.6278559 71.4535377,14.6006576 C74.579804,8.27972363 67.4567511,2.15372032 70.312501,0.648553233 C73.1682509,-0.856613857 79.5416461,2.17363943 90.3054237,8.4383072 C100.341329,14.2793434 111.697085,23.7801334 116.076585,31.1803947 C125.153217,46.5176344 117.464224,54.2221765 117.464224,54.2221765 C117.464224,54.2221765 135.742484,56.2460868 140.492801,64.6017631 C145.243117,72.9574395 139.68395,84.1235367 139.68395,84.1235367 C139.68395,84.1235367 158.03146,87.6523757 161.421515,100.853386 C164.811569,114.054396 158.176317,124.215644 158.176317,124.215644 C158.176317,124.215644 170.812977,126.54274 178.306434,135.392732 C181.779493,139.494516 183.790398,146.047041 183.467675,152.123361 C182.448645,171.309923 155.450231,173.241266 155.450231,173.241266 C155.450231,173.241266 131.202741,175.473165 107.732542,175.199562 C90.9323072,175.003714 74.5302384,172.480025 67.7053128,171.743889 C51.3458561,169.979359 32.5213301,174.747254 32.5213301,174.747254 C32.5213301,174.747254 1.13194479,179.385854 0.327039139,153.317086 C-0.477866511,127.248318 25.4495638,124.21564 25.4495638,124.21564 C25.4495638,124.21564 17.8098257,111.609896 22.3334346,100.127079 C24.5437895,94.516272 28.4822131,90.3164204 33.2752882,87.745276 C38.2914963,85.0544366 44.1186677,84.1235367 44.1186677,84.1235367 C44.1186677,84.1235367 37.3971762,77.5706408 41.0670723,63.8365046 C44.7369685,50.1023685 65.4000192,41.5889162 65.4000192,41.5889162 C65.4000192,41.5889162 61.9328913,37.3139582 63.059691,31.1803943 Z";
const MOUTH_D = "M91.6943358,133.892249 C81.306745,133.988023 65.7948132,133.372517 62.5312647,132.847239 C59.2677162,132.321961 56.3988549,135.613933 59.9166954,138.800353 C62.0799078,140.759766 66.1073897,146.439659 74.0541559,150.148788 C79.0305107,152.471486 85.6925176,154.225538 91.6943358,154.225538 C99.2692444,154.225538 105.655857,152.150425 112.650387,148.528935 C120.047821,144.698838 126.092905,138.802324 126.092904,137.172511 C126.092903,134.001654 125.374346,133.440478 124.027501,132.847239 C122.680656,132.254 102.754233,133.790276 91.6943358,133.892249 Z";
// His hand (armhand-copy › Path-16), in the frame of his raised arm: the hand points up, its wrist at (3.5, 23).
const HAND_D = "M5.53858107,24.7389724 L6.39924087,24.7389721 C6.39924087,24.7389721 10.7835306,16.5304872 11.5189786,12.3611177 C12.2544267,8.19174818 11.8004795,3.76369825 11.0876156,2.44561613 C10.3747516,1.12753401 4.35182503,-2.47561131 3.22740227,4.3037333 C2.10297951,11.0830779 0.173047645,23.193542 0.173047645,23.193542 L5.53858107,24.7389724 Z";
// His legs (apendages › leg 1, leg 2), with the transforms his file gives them.
const LEGS = [
  { d: "M5.62987271,7.19361891 L5.62987271,53.5407524 C5.62987271,58.089929 0.489148558,63.0461342 0.489148558,63.0461342 C0.489148558,63.0461342 17.1709994,80.5658246 19.4326842,77.8121432 C21.694369,75.0584617 12.3524347,60.014808 12.3524347,60.014808 L15.3118212,6.18735466 L5.62987271,7.19361891 Z", m: "matrix(-1 0 0 1 85.79419 146.64522)", hip: [75.3, 153.3] },
  { d: "M34.7891012,1.51498605 L34.7891012,47.8621195 C34.7891012,52.4112962 29.6483771,57.3675013 29.6483771,57.3675013 C29.6483771,57.3675013 46.3302279,74.8871917 48.5919127,72.1335103 C50.8535975,69.3798289 41.5116632,54.3361752 41.5116632,54.3361752 L44.4710497,0.508721809 L34.7891012,1.51498605 Z", m: "matrix(-1 0 0 1 144.11265 146.64522)", hip: [104.5, 148] },
];
// His three high-five lines (Group-2), centred on x = 0 with their base at y = 0.
const LINES = '<path d="M2.85 0 L7.16 -13.82"/><path d="M-2.85 0 L-7.16 -13.82"/><path d="M0 0 L0 -13.81"/>';

// Skeleton, in pal.svg's coordinates. Arms are built as the pal's left arm (viewer's left) and mirrored for
// the right, so every angle means the same thing on both sides. Rest pose: arm straight down.
export const MIRROR_X = 183.4; // his mirror (translate(183.4 0) scale(-1 1))
export const JOINTS = { shoulder: [38.4, 99], elbow: [38.4, 146.9], wrist: [38.4, 190.7], feet: [91.7, 224] };
const UPPER_W = 6.0; // his upper-arm width
const FORE_W = 6.6; // his forearm width
const HAND_TURN = 181.57; // lines his hand up with the forearm in the rest pose

// A pose: each arm has raise (degrees out from hanging straight down; 90 is straight out sideways, 180 straight
// up), bend (elbow; negative curls down, positive curls up), wrist (degrees) and hand (1 or -1: which way his
// hand's curve faces; values between turn it over). Legs turn at the hip (positive kicks the foot outward).
// tilt leans the whole pal (degrees, about the feet); hop lifts it; squash < 1 squats.
const HANG = { raise: 56, bend: -46, wrist: 0, hand: 1 }; // his hanging arm
const UP = { raise: 133.6, bend: 44.8, wrist: 0, hand: 1 }; // his raised arm

export const POSES = {
  stand: { label: "Stand", note: "His pal as drawn: both arms hanging.", armL: HANG, armR: HANG, legL: 0, legR: 0, tilt: 0, hop: 0, squash: 1, expression: "happy" },
  wave: { label: "Wave", note: "His waving arm, with his motion lines at the hand.", armL: UP, armR: HANG, legL: 0, legR: 0, tilt: 0, hop: 0, squash: 1, expression: "happy", lines: "L" },
  cheer: { label: "Cheer", note: "Both of his raised arms, mid-hop.", armL: { ...UP, raise: 150, bend: 22 }, armR: { ...UP, raise: 150, bend: 22 }, legL: 10, legR: -8, tilt: 0, hop: 10, squash: 1.02, expression: "laugh" },
  sleepy: { label: "Sleepy", note: "Arms loose, a slow lean, his three z's.", armL: { ...HANG, raise: 28, bend: -22 }, armR: { ...HANG, raise: 28, bend: -22 }, legL: 0, legR: 0, tilt: -5, hop: 0, squash: 0.97, expression: "sleepy", zzz: true },
  point: { label: "Point", note: "Arm straight out, eyes on the thing.", armL: HANG, armR: { raise: 96, bend: -4, wrist: 0, hand: 1 }, legL: 0, legR: 0, tilt: 2, hop: 0, squash: 1, expression: "happy", look: [4, -1] },
  send: { label: "Send", note: "Tosses a note to a pal: the moment a log goes out.", armL: { ...HANG, raise: 40, bend: -30 }, armR: { raise: 146, bend: 12, wrist: -12, hand: 1 }, legL: 0, legR: -10, tilt: 3, hop: 0, squash: 1, expression: "grin", look: [4, -3], note2: true },
  proud: { label: "Proud", note: "Hands on hips: hands tuck behind the body.", armL: { raise: 62, bend: -118, wrist: 0, hand: -1 }, armR: { raise: 62, bend: -118, wrist: 0, hand: -1 }, legL: 4, legR: -4, tilt: -2, hop: 0, squash: 1, expression: "proud" },
  oh: { label: "Oh!", note: "Hands up by the face.", armL: { raise: 105, bend: 70, wrist: 10, hand: 1 }, armR: { raise: 105, bend: 70, wrist: 10, hand: 1 }, legL: 6, legR: -6, tilt: 0, hop: 4, squash: 1, expression: "surprised", look: [0, -2] },
  highfive: { label: "High-five", note: "One half of his high-five; pair two with highFivePair().", armL: HANG, armR: { raise: 158, bend: 16, wrist: -6, hand: 1 }, legL: 0, legR: 0, tilt: 10, hop: 0, squash: 1, expression: "happy", look: [3, -3] },
};

export const EXPRESSIONS = {
  happy: { label: "Happy", eyes: ["open", "open"], mouth: "smile" },
  grin: { label: "Grin", eyes: ["open", "open"], mouth: "grin" },
  wink: { label: "Wink", eyes: ["open", "arc"], mouth: "grin" },
  laugh: { label: "Laugh", eyes: ["arc", "arc"], mouth: "laugh" },
  sleepy: { label: "Sleepy", eyes: ["shut", "shut"], mouth: "small" },
  surprised: { label: "Oh!", eyes: ["wide", "wide"], mouth: "oh" },
  proud: { label: "Proud", eyes: ["lid", "lid"], mouth: "smile" },
};

const f = (n) => +(+n).toFixed(3);

function defs(id) {
  return `<defs><linearGradient id="${id}b" gradientUnits="userSpaceOnUse" x1="70.4" y1="0" x2="173" y2="234"><stop offset="0" stop-color="#9b6c47"/><stop offset="0.72" stop-color="#693f19"/><stop offset="1" stop-color="#7c522e"/></linearGradient><radialGradient id="${id}s" cx="0.5" cy="0.4" r="0.62"><stop offset="0.72" stop-color="#ffffff"/><stop offset="1" stop-color="#ddd3c7"/></radialGradient><linearGradient id="${id}p" x1="0.5" y1="0.28" x2="0.5" y2="0.94"><stop offset="0" stop-color="#000000"/><stop offset="1" stop-color="#2e2e2e"/></linearGradient><linearGradient id="${id}m" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ddd3c7"/><stop offset="0.38" stop-color="#ffffff"/></linearGradient><clipPath id="${id}c"><path d="${BODY_D}"/></clipPath></defs>`;
}

// ---- Transforms (strings for SVG attributes) -------------------------------------------------------------
const [SX, SY] = JOINTS.shoulder, [EX, EY] = JOINTS.elbow, [WX, WY] = JOINTS.wrist, [FX, FY] = JOINTS.feet;
export const T = {
  pal: (p) => `translate(0 ${f(-(p.hop || 0))}) rotate(${f(p.tilt || 0)} ${FX} ${FY}) translate(${FX} ${FY}) scale(${f(1 / Math.sqrt(p.squash || 1))} ${f(p.squash || 1)}) translate(${-FX} ${-FY})`,
  arm: (a) => `rotate(${f(a.raise)} ${SX} ${SY})`,
  fore: (a) => `rotate(${f(a.bend)} ${EX} ${EY})`,
  hand: (a) => `translate(${WX} ${WY}) rotate(${f(a.wrist || 0)}) scale(${f(a.hand ?? 1)} 1) rotate(${HAND_TURN}) translate(-3.5 -23)`,
  leg: (i, deg) => `rotate(${f(i === 0 ? deg : -deg)} ${LEGS[i].hip[0]} ${LEGS[i].hip[1]})`,
};

// ---- Parts ---------------------------------------------------------------------------------------------
function arm(side, a, lines) {
  const s = side === "L" ? "" : ` transform="translate(${MIRROR_X} 0) scale(-1 1)"`;
  const noise = lines ? `<g data-part="lines${side}" transform="translate(6 -4)" stroke="${INK}" stroke-width="1.6" stroke-linecap="round" fill="none">${LINES}</g>` : "";
  return `<g${s}><g data-part="arm${side}" transform="${T.arm(a)}"><path d="M${SX} ${SY} L${EX} ${EY}" stroke="${INK}" stroke-width="${UPPER_W}" stroke-linecap="round" fill="none"/><g data-part="fore${side}" transform="${T.fore(a)}"><path d="M${EX} ${EY} L${WX} ${WY}" stroke="${INK}" stroke-width="${FORE_W}" stroke-linecap="round" fill="none"/><g data-part="hand${side}" transform="${T.hand(a)}"><path d="${HAND_D}" fill="${INK}"/>${noise}</g></g></g></g>`;
}

function legs(p) {
  return LEGS.map((l, i) => `<g data-part="leg${i ? "R" : "L"}" transform="${T.leg(i, i ? p.legR || 0 : p.legL || 0)}"><path d="${l.d}" transform="${l.m}" fill="${INK}"/></g>`).join("");
}

// Eyes sit in his eye boxes: left at (41.5786, 72.8551), right at (102.3456, 72.8551), each 39.8 x 51.2.
const EYE_X = [41.5786, 102.3456], EYE_Y = 72.8551, ECX = 19.9097, ECY = 26.076, ERX = 19.8914, ERY = 25.611;
function eye(kind, i, id, look) {
  const [lx, ly] = look || [0, 0];
  const g = (inner) => `<g transform="translate(${EYE_X[i]} ${EYE_Y})">${inner}</g>`;
  const white = `<ellipse cx="${ECX}" cy="${ECY}" rx="${ERX}" ry="${ERY}" fill="url(#${id}s)"/>`;
  const pupil = (k = 1) => `<ellipse cx="${f(17.3676 + lx)}" cy="${f(26.25 + ly)}" rx="${f(9.9481 * k)}" ry="${f(15.368 * k)}" fill="url(#${id}p)" stroke="#000000" stroke-width="1.4516"/>`;
  if (kind === "open") return g(white + pupil());
  if (kind === "wide") return g(`<g transform="translate(${ECX} ${ECY}) scale(1.07) translate(${-ECX} ${-ECY})">${white}<ellipse cx="${f(ECX + lx)}" cy="${f(ECY + ly)}" rx="7.4" ry="11.2" fill="url(#${id}p)" stroke="#000000" stroke-width="1.4516"/></g>`);
  // His sleepy lid (pal-sleepy.svg) and the same curve turned over for a happy squint.
  if (kind === "shut") return g(`<path d="M4.9097 29.076 Q19.9097 42.076 34.9097 29.076" fill="none" stroke="${INK}" stroke-width="4.6" stroke-linecap="round"/>`);
  if (kind === "arc") return g(`<path d="M4.9097 32.076 Q19.9097 15.076 34.9097 32.076" fill="none" stroke="${INK}" stroke-width="4.6" stroke-linecap="round"/>`);
  if (kind === "lid") {
    // Half-closed: body-coloured lid over the top of the eye, drawn in body space so his gradient lines up.
    const cx = EYE_X[i] + ECX, cy = EYE_Y + ECY, ly2 = cy - 3, dx = ERX * Math.sqrt(1 - ((ly2 - cy) / ERY) ** 2);
    const lid = `<path d="M${f(cx - dx - 0.6)} ${f(ly2)} A${f(ERX + 0.6)} ${f(ERY + 0.6)} 0 0 1 ${f(cx + dx + 0.6)} ${f(ly2)} Z" fill="url(#${id}b)"/><path d="M${f(cx - dx)} ${f(ly2)} L${f(cx + dx)} ${f(ly2)}" stroke="${INK}" stroke-width="3.6" stroke-linecap="round"/>`;
    return g(white + pupil()) + lid;
  }
  return "";
}

const MOUTH_SCALE = { smile: [1, 1], grin: [1.05, 1.32], laugh: [1.08, 1.6], small: [0.7, 0.55] };
function mouth(kind, id) {
  if (kind === "oh") return `<ellipse cx="91.9" cy="145" rx="9.5" ry="11.5" fill="${INK}"/><ellipse cx="91.9" cy="149.5" rx="5.6" ry="4.6" fill="#5a2f14"/>`;
  const [sx, sy] = MOUTH_SCALE[kind] || [1, 1];
  const t = sx === 1 && sy === 1 ? "" : ` transform="translate(91.7 133) scale(${sx} ${sy}) translate(-91.7 -133)"`;
  return `<path d="${MOUTH_D}" fill="url(#${id}m)"${t}/>`;
}

// blink: shut any open eye (his sleepy lid), for a 120 ms blink.
export function face(expression, id, look, blink) {
  const e = EXPRESSIONS[expression] || EXPRESSIONS.happy;
  const k = (kind) => (blink && kind !== "arc" ? "shut" : kind);
  return eye(k(e.eyes[0]), 0, id, look) + eye(k(e.eyes[1]), 1, id, look) + mouth(e.mouth, id);
}

function zzz() {
  return `<g data-part="zzz" fill="none" stroke="${BROWN}" stroke-linecap="round" stroke-linejoin="round"><path d="M158 -6 h22 l-22 24.2 h22" stroke-width="5.24"/><path d="M186 -29 h15 l-15 16.5 h15" stroke-width="3.57"/><path d="M206 -46 h10 l-10 11 h10" stroke-width="3"/></g>`;
}

// A folded note for "send": cream paper in his brown, with a little trail. The only drawn prop.
export function note(x, y, rot = -18) {
  return `<g data-part="note" transform="translate(${f(x)} ${f(y)}) rotate(${rot}) scale(1.2)"><path d="M-46 30 C-34 24 -26 22 -18 14" fill="none" stroke="${BROWN}" stroke-width="2.6" stroke-linecap="round" stroke-dasharray="1 7"/><path d="M-13 -9 H13 V9 H-13 Z" fill="${CREAM}" stroke="${BROWN}" stroke-width="2.6" stroke-linejoin="round"/><path d="M-13 -9 L0 2 L13 -9" fill="none" stroke="${BROWN}" stroke-width="2.6" stroke-linejoin="round" stroke-linecap="round"/></g>`;
}

// ---- Forward kinematics (for placing props and pairing pals) ------------------------------------------
const mul = (a, b) => [a[0] * b[0] + a[2] * b[1], a[1] * b[0] + a[3] * b[1], a[0] * b[2] + a[2] * b[3], a[1] * b[2] + a[3] * b[3], a[0] * b[4] + a[2] * b[5] + a[4], a[1] * b[4] + a[3] * b[5] + a[5]];
const tr = (x, y) => [1, 0, 0, 1, x, y];
const rot = (deg, cx = 0, cy = 0) => { const r = (deg * Math.PI) / 180, c = Math.cos(r), s = Math.sin(r); return mul(tr(cx, cy), mul([c, s, -s, c, 0, 0], tr(-cx, -cy))); };
const sc = (x, y) => [x, 0, 0, y, 0, 0];
const ap = (m, [x, y]) => [m[0] * x + m[2] * y + m[4], m[1] * x + m[3] * y + m[5]];

export function palMatrix(p) {
  const s = p.squash || 1;
  return [tr(0, -(p.hop || 0)), rot(p.tilt || 0, FX, FY), tr(FX, FY), sc(1 / Math.sqrt(s), s), tr(-FX, -FY)].reduce(mul);
}
// Where the tip of a hand is, in pal coordinates (before any outer placement).
export function handTip(p, side) {
  const a = side === "L" ? p.armL : p.armR;
  let m = [palMatrix(p), side === "R" ? mul(tr(MIRROR_X, 0), sc(-1, 1)) : [1, 0, 0, 1, 0, 0], rot(a.raise, SX, SY), rot(a.bend, EX, EY), tr(WX, WY), rot(a.wrist || 0), sc(a.hand ?? 1, 1), rot(HAND_TURN), tr(-3.5, -23)].reduce(mul);
  return ap(m, [7, 0]);
}

// ---- Whole pal ----------------------------------------------------------------------------------------
// opts: { id: gradient-id prefix (unique per page), expression, look }
export function pal(pose, opts = {}) {
  const p = typeof pose === "string" ? POSES[pose] : pose;
  const id = opts.id || "pz";
  const expr = opts.expression || p.expression || "happy";
  const look = opts.look || p.look;
  let extra = "";
  if (p.zzz) extra += zzz();
  if (p.note2) { const [x, y] = handTip(p, "R"); extra += note(x + 8, y - 30); }
  return `${defs(id)}<g data-part="pal" transform="${T.pal(p)}">${legs(p)}${arm("L", p.armL, p.lines === "L")}${arm("R", p.armR, p.lines === "R")}<g data-part="body" transform="translate(0.2017 0)"><path d="${BODY_D}" fill="url(#${id}b)"/><path d="${BODY_D}" fill="none" stroke="${CREAM}" stroke-opacity="0.3" stroke-width="7.258" clip-path="url(#${id}c)"/><g data-part="face">${face(expr, id, look)}</g></g></g>${extra}`;
}

// Single pals share one frame so they swap without jumping.
export const VIEWBOX = [-82, -70, 348, 300];
export function palSVG(pose, opts = {}) {
  const [x, y, w, h] = opts.viewBox || VIEWBOX;
  const size = opts.width ? ` width="${opts.width}" height="${f((opts.width * h) / w)}"` : ` width="${w}" height="${h}"`;
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${x} ${y} ${w} ${h}"${size}>${pal(pose, opts)}</svg>`;
}

// Two pals high-fiving: the left pal raises its right hand; the right pal is its mirror image. Their hands meet.
export function highFivePair(opts = {}) {
  const p = POSES.highfive;
  const [hx, hy] = handTip(p, "R");
  const gap = 2; // hands just touching
  const axis = hx + gap / 2; // mirror line
  const left = pal(p, { ...opts, id: (opts.id || "hf") + "a" });
  const right = pal(p, { ...opts, id: (opts.id || "hf") + "b", expression: opts.expressionB || opts.expression });
  const lines = `<g data-part="lines" transform="translate(${f(axis)} ${f(hy - 6)})" stroke="${INK}" stroke-width="1.6" stroke-linecap="round" fill="none">${LINES}</g>`;
  return { axis, top: hy, body: `<g data-part="palA">${left}</g><g data-part="palB" transform="translate(${f(2 * axis)} 0) scale(-1 1)">${right}</g>${lines}` };
}
export function highFiveSVG(opts = {}) {
  const hf = highFivePair(opts);
  const x0 = -40, w = 2 * hf.axis + 80, y0 = Math.min(-20, hf.top - 30), h = 250 - y0;
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${f(x0)} ${f(y0)} ${f(w)} ${f(h)}" width="${Math.round(w)}" height="${Math.round(h)}">${hf.body}</svg>`;
}

// ---- Animation helpers (the playground uses these) -----------------------------------------------------
const lerp = (a, b, t) => a + (b - a) * t;
const lerpArm = (a, b, t) => ({ raise: lerp(a.raise, b.raise, t), bend: lerp(a.bend, b.bend, t), wrist: lerp(a.wrist || 0, b.wrist || 0, t), hand: lerp(a.hand ?? 1, b.hand ?? 1, t) });
export function mix(a, b, t) {
  return { ...b, armL: lerpArm(a.armL, b.armL, t), armR: lerpArm(a.armR, b.armR, t), legL: lerp(a.legL || 0, b.legL || 0, t), legR: lerp(a.legR || 0, b.legR || 0, t), tilt: lerp(a.tilt || 0, b.tilt || 0, t), hop: lerp(a.hop || 0, b.hop || 0, t), squash: lerp(a.squash || 1, b.squash || 1, t) };
}
// Set an inline pal's joints to a pose without rebuilding it. root: the element containing pal() markup.
export function applyPose(root, p) {
  const set = (part, v) => { const el = root.querySelector(`[data-part="${part}"]`); if (el) el.setAttribute("transform", v); };
  set("pal", T.pal(p));
  for (const s of ["L", "R"]) { const a = s === "L" ? p.armL : p.armR; set("arm" + s, T.arm(a)); set("fore" + s, T.fore(a)); set("hand" + s, T.hand(a)); }
  set("legL", T.leg(0, p.legL || 0));
  set("legR", T.leg(1, p.legR || 0));
}
