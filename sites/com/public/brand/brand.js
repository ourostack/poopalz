// Brand studio: live pals (hero, playground, motion loops) driven by the same rig that writes the SVG files.
import { POSES, EXPRESSIONS, pal, face, applyPose, mix, palSVG, VIEWBOX, JOINTS, MIRROR_X } from "/brand/rig.js";

const NS = "http://www.w3.org/2000/svg";
const reduce = matchMedia("(prefers-reduced-motion: reduce)").matches;
const clone = (o) => JSON.parse(JSON.stringify(o));
const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
const springOut = (x) => { const c1 = 1.70158, c3 = c1 + 1; return 1 + c3 * (x - 1) ** 3 + c1 * (x - 1) ** 2; };
const [SX, SY] = JOINTS.shoulder;
const L1 = JOINTS.elbow[1] - SY, L2 = JOINTS.wrist[1] - JOINTS.elbow[1];
const actors = [];

// Small loops layered on top of a pose. t in seconds.
const LOOPS = {
  wave: (p, t) => { p.armL.bend += 18 * Math.sin(t * 2 * Math.PI); p.armL.wrist += 10 * Math.sin(t * 2 * Math.PI - 0.6); },
  cheer: (p, t) => { const b = Math.abs(Math.sin((t * Math.PI) / 0.6)); p.hop = (p.hop || 0) - 6 + 12 * b; p.squash = 1 + 0.03 * (b - 0.5); p.armL.raise += 6 * b; p.armR.raise += 6 * b; },
  sleepy: (p, t) => { p.squash = (p.squash || 1) * (1 + 0.015 * Math.sin((t * 2 * Math.PI) / 4)); p.tilt += 1.2 * Math.sin((t * 2 * Math.PI) / 4); },
  breathe: (p, t) => { p.squash = (p.squash || 1) * (1 + 0.008 * Math.sin((t * 2 * Math.PI) / 3.2)); },
};

class Actor {
  constructor(host, poseName, { id, loop, label }) {
    this.id = id;
    this.name = poseName;
    this.pose = clone(POSES[poseName]);
    this.expression = this.pose.expression;
    this.look = this.pose.look || [0, 0];
    this.loop = loop || "breathe";
    this.visible = true;
    const [x, y, w, h] = VIEWBOX;
    host.innerHTML = `<svg xmlns="${NS}" viewBox="${x} ${y} ${w} ${h}" role="img" aria-label="${label || POSES[poseName].label}">${pal(this.pose, { id })}</svg>`;
    this.svg = host.querySelector("svg");
    this.faceEl = this.svg.querySelector('[data-part="face"]');
    new IntersectionObserver(([e]) => (this.visible = e.isIntersecting)).observe(host);
    actors.push(this);
    if (!reduce) this.scheduleBlink();
  }
  setFace(expression, blink) { this.faceEl.innerHTML = face(expression, this.id, this.look, blink); }
  boing() {
    if (reduce) return;
    this.faceEl.classList.remove("face-boing");
    void this.faceEl.getBBox();
    this.faceEl.classList.add("face-boing");
  }
  scheduleBlink() {
    setTimeout(() => {
      const eyes = EXPRESSIONS[this.expression].eyes;
      if (this.visible && !this.dragging && eyes.some((e) => e !== "arc" && e !== "shut")) {
        this.setFace(this.expression, true);
        setTimeout(() => this.setFace(this.expression), 120);
      }
      this.scheduleBlink();
    }, 3000 + Math.random() * 3000);
  }
  animateTo(target, ms = 420) {
    if (reduce) { this.pose = target; this.anim = null; this.render(0); return; }
    this.anim = { from: clone(this.current || this.pose), to: target, t0: performance.now(), ms };
    this.pose = target;
  }
  props(poseName) {
    this.svg.querySelectorAll('[data-part="zzz"], [data-part="note"]').forEach((n) => n.remove());
    if (!poseName) return;
    const tmp = document.createElementNS(NS, "svg");
    tmp.innerHTML = pal(POSES[poseName], { id: "tmp" });
    tmp.querySelectorAll('[data-part="zzz"], [data-part="note"]').forEach((n) => { n.classList.add("pop"); this.svg.appendChild(n); });
  }
  render(now) {
    let p = this.pose;
    if (this.anim) {
      const k = Math.min(1, (now - this.anim.t0) / this.anim.ms);
      p = mix(this.anim.from, this.anim.to, springOut(k));
      if (k >= 1) this.anim = null;
    }
    this.current = p;
    if (!reduce && this.loop && LOOPS[this.loop] && !this.dragging) { p = clone(p); LOOPS[this.loop](p, now / 1000); }
    applyPose(this.svg, p);
  }
}

function tick(now) {
  for (const a of actors) if (a.visible) a.render(now);
  requestAnimationFrame(tick);
}

// ---- Hero: a pal waving hello. Tap it for a cheer. -----------------------------------------------------
const heroHost = document.getElementById("hero-stage");
if (heroHost) {
  const hero = new Actor(heroHost, "wave", { id: "hero", loop: "wave", label: "The Poopalz pal, waving hello" });
  hero.svg.addEventListener("click", () => {
    hero.loop = "cheer"; hero.animateTo(clone(POSES.cheer)); hero.expression = "laugh"; hero.setFace("laugh"); hero.boing();
    clearTimeout(hero.back);
    hero.back = setTimeout(() => { hero.loop = "wave"; hero.animateTo(clone(POSES.wave)); hero.expression = "happy"; hero.setFace("happy"); }, 1800);
  });
}

// ---- Motion loops ---------------------------------------------------------------------------------------
document.querySelectorAll(".loop").forEach((fig, i) => {
  const name = fig.dataset.loop;
  const holder = document.createElement("div");
  fig.querySelector("img").replaceWith(holder);
  new Actor(holder, name, { id: "loop" + i, loop: name });
});

// ---- Playground ------------------------------------------------------------------------------------------
const stage = document.getElementById("stage");
if (stage) {
  const p = new Actor(stage, "stand", { id: "play", loop: "breathe", label: "A pal you can pose" });
  const poseBtns = document.getElementById("pose-btns");
  const faceBtns = document.getElementById("face-btns");
  const sliders = document.getElementById("sliders");

  const press = (group, key) => group.querySelectorAll("button").forEach((b) => b.setAttribute("aria-pressed", String(b.dataset.key === key)));
  const setExpression = (k) => { p.expression = k; p.setFace(k); p.boing(); press(faceBtns, k); };

  for (const [k, v] of Object.entries(POSES)) {
    const b = document.createElement("button");
    b.type = "button"; b.dataset.key = k; b.textContent = v.label; b.setAttribute("aria-pressed", String(k === "stand"));
    b.addEventListener("click", () => {
      p.name = k; p.loop = LOOPS[k] ? k : "breathe";
      p.look = v.look || [0, 0];
      p.animateTo(clone(v));
      p.props(k);
      setExpression(v.expression);
      press(poseBtns, k);
      syncSliders(v);
    });
    poseBtns.appendChild(b);
  }
  for (const [k, v] of Object.entries(EXPRESSIONS)) {
    const b = document.createElement("button");
    b.type = "button"; b.dataset.key = k; b.textContent = v.label; b.setAttribute("aria-pressed", String(k === "happy"));
    b.addEventListener("click", () => setExpression(k));
    faceBtns.appendChild(b);
  }

  // Joint sliders
  const SL = [
    ["Left arm", (q) => q.armL, "raise", -40, 220], ["Left elbow", (q) => q.armL, "bend", -160, 160],
    ["Right arm", (q) => q.armR, "raise", -40, 220], ["Right elbow", (q) => q.armR, "bend", -160, 160],
    ["Left leg", (q) => q, "legL", -35, 35], ["Right leg", (q) => q, "legR", -35, 35], ["Lean", (q) => q, "tilt", -15, 15],
  ];
  const inputs = SL.map(([label, get, key, min, max], i) => {
    const l = document.createElement("label");
    l.innerHTML = `<span>${label}</span><input type="range" min="${min}" max="${max}" step="1" data-i="${i}"><output></output>`;
    sliders.appendChild(l);
    const input = l.querySelector("input"), out = l.querySelector("output");
    input.addEventListener("input", () => {
      manual();
      get(p.pose)[key] = +input.value;
      out.textContent = input.value + "°";
    });
    return { input, out, get, key };
  });
  function syncSliders(q) { for (const s of inputs) { const v = Math.round(s.get(q)[s.key] || 0); s.input.value = v; s.out.textContent = v + "°"; } }
  syncSliders(p.pose);

  function manual() {
    if (p.anim) { p.pose = clone(p.current); p.anim = null; }
    p.loop = null; p.name = "custom";
    p.props(null);
    press(poseBtns, null);
  }

  // Drag targets: a fat invisible circle on each hand and foot.
  const hit = (parent, cx, cy, r, grab) => {
    const c = document.createElementNS(NS, "circle");
    c.setAttribute("cx", cx); c.setAttribute("cy", cy); c.setAttribute("r", r);
    c.setAttribute("fill", "transparent"); c.setAttribute("class", "hit"); c.dataset.grab = grab;
    parent.appendChild(c);
  };
  for (const s of ["L", "R"]) hit(p.svg.querySelector(`[data-part="hand${s}"]`), 5, 10, 24, "hand" + s);
  hit(p.svg.querySelector('[data-part="legL"]'), 73, 214, 20, "legL");
  hit(p.svg.querySelector('[data-part="legR"]'), 101, 208, 20, "legR");

  const toPal = (e) => {
    const m = p.svg.querySelector('[data-part="pal"]').getScreenCTM().inverse();
    const pt = new DOMPoint(e.clientX, e.clientY).matrixTransform(m);
    return [pt.x, pt.y];
  };
  const lookAt = ([x, y]) => {
    const dx = x - 92, dy = y - 99, d = Math.hypot(dx, dy) || 1;
    p.look = [(4.5 * dx) / d, (4 * dy) / d];
    p.setFace(p.expression);
  };
  const wrap = (a, near) => { while (a - near > 180) a -= 360; while (a - near < -180) a += 360; return a; };

  function solveArm(side, [x, y]) {
    if (side === "R") x = MIRROR_X - x;
    const a = side === "L" ? p.pose.armL : p.pose.armR;
    const dx = x - SX, dy = y - SY;
    const d = clamp(Math.hypot(dx, dy), Math.abs(L1 - L2) + 8, L1 + L2 - 0.5);
    const phi = (Math.atan2(dy, dx) * 180) / Math.PI;
    const alpha = (Math.acos(clamp((L1 * L1 + d * d - L2 * L2) / (2 * L1 * d), -1, 1)) * 180) / Math.PI;
    const beta = (Math.acos(clamp((L1 * L1 + L2 * L2 - d * d) / (2 * L1 * L2), -1, 1)) * 180) / Math.PI;
    const sign = a.bend >= 0 ? 1 : -1;
    a.bend = sign * (180 - beta);
    a.raise = wrap(phi - sign * alpha - 90, a.raise);
  }
  function solveLeg(side, [x, y]) {
    const hip = side === "L" ? [75.3, 153.3] : [104.5, 148];
    const deg = clamp((Math.atan2(-(x - hip[0]), y - hip[1]) * 180) / Math.PI, -35, 35);
    p.pose[side === "L" ? "legL" : "legR"] = side === "L" ? deg : -deg;
  }

  let grab = null;
  p.svg.addEventListener("pointerdown", (e) => {
    const target = e.target.closest("[data-grab]");
    stage.classList.add("touched");
    if (!target) {
      if (e.target.closest('[data-part="body"]')) {
        const was = p.expression;
        p.setFace("laugh"); p.boing();
        clearTimeout(p.giggle);
        p.giggle = setTimeout(() => p.setFace(was), 700);
      }
      return;
    }
    e.preventDefault();
    manual();
    grab = target.dataset.grab;
    p.dragging = true;
    p.svg.setPointerCapture(e.pointerId);
  });
  p.svg.addEventListener("pointermove", (e) => {
    if (!grab) return;
    const pt = toPal(e);
    if (grab.startsWith("hand")) solveArm(grab.slice(4), pt); else solveLeg(grab.slice(3), pt);
    lookAt(pt);
    syncSliders(p.pose);
  });
  const drop = () => { grab = null; p.dragging = false; };
  p.svg.addEventListener("pointerup", drop);
  p.svg.addEventListener("pointercancel", drop);

  document.getElementById("reset").addEventListener("click", () => poseBtns.querySelector('[data-key="stand"]').click());
  document.getElementById("dl").addEventListener("click", () => {
    const q = clone(p.current || p.pose);
    const src = POSES[p.name] || {};
    if (p.name !== "custom") { q.zzz = src.zzz; q.note2 = src.note2; q.lines = src.lines; } else { q.zzz = q.note2 = q.lines = undefined; }
    const svg = palSVG(q, { id: "pal", expression: p.expression, look: p.look });
    const a = document.createElement("a");
    a.href = URL.createObjectURL(new Blob([svg], { type: "image/svg+xml" }));
    a.download = `pal-${p.name}-${p.expression}.svg`;
    document.body.appendChild(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(a.href), 2000);
  });
}

// ---- Swatches: tap to copy the hex ----------------------------------------------------------------------
document.querySelectorAll(".sw").forEach((sw) => {
  sw.tabIndex = 0;
  sw.setAttribute("role", "button");
  sw.setAttribute("aria-label", `Copy ${sw.querySelector("b").textContent} ${sw.dataset.hex}`);
  const copy = async () => {
    try { await navigator.clipboard.writeText(sw.dataset.hex); } catch { return; }
    sw.classList.add("copied");
    setTimeout(() => sw.classList.remove("copied"), 1200);
  };
  sw.addEventListener("click", copy);
  sw.addEventListener("keydown", (e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); copy(); } });
});

requestAnimationFrame(tick);
