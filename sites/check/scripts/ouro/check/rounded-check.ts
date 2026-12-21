export { findHardCornerIssues };
export type { HardCornerOptions };

import type { PageIssue } from "./size-check.ts";

// Runs in the page (page.evaluate), so nothing in it may close over anything outside its function. Only for an app that
// declares a rounded corner family (ouro-check.json "corners": "rounded"); a theme with square corners declares nothing,
// and the rule never runs there.
//
//   hard-corner  the theme's --radius, when the page defines it, so small (with --ouro-radius-scale) that the md step
//                Ouro's fields and listboxes round with (0.8 × --radius) draws under `min` px: every rounded-ouro-* step
//                and control radius scales from it, so each comes out hard. And a control (a button, a text field, a
//                select or a combobox), a popup (a menu, a listbox, a dialog, a tooltip, an open [popover], an anchored
//                layer or a data-ouro-panel) or a raised surface (one with a drop shadow) that draws its edge with a
//                fill, a border or a shadow, and has a corner under `min` px, or under a quarter of its shorter side
//                when that is smaller, so a small chip passes with a small radius. A corner on an edge the surface
//                shares with the screen, with a box around it that draws or clips, or with another surface it judges
//                (a joined button group) belongs to that edge, and is left alone. One finding for each kind of element
//                (its tag, role, classes and radius), naming how many more there are.
//
// An element opts out with data-ouro-allow="hard-corner" and a reason in data-ouro-allow-why, as the other rules do.

interface HardCornerOptions {
  /** The corner radius, in CSS pixels, under which a control's or a popup's corner reads hard. */
  min?: number;
}

function findHardCornerIssues({ min = 6 }: HardCornerOptions = {}): PageIssue[] {
  const issues: PageIssue[] = [];
  const counter = window as unknown as { __ouroCheckRef?: number };
  const ref = (el: Element) => {
    counter.__ouroCheckRef = (counter.__ouroCheckRef ?? 0) + 1;
    const id = `h${counter.__ouroCheckRef}`;
    el.setAttribute("data-ouro-check-ref", [el.getAttribute("data-ouro-check-ref"), id].filter(Boolean).join(" "));
    return id;
  };
  const px = (n: number) => `${Math.round(n * 10) / 10}px`;
  const CONTROLS =
    "button, [role=button], select, textarea, input:not([type=checkbox], [type=radio], [type=range], [type=color], [type=file], [type=hidden], [type=image]), [role=combobox], [role=textbox], [role=searchbox], [role=spinbutton]";
  const POPUPS = "[role=menu], [role=listbox], [role=dialog], [role=alertdialog], [role=tooltip], dialog[open], [popover]:popover-open, [data-side][data-open], [data-ouro-panel]";
  const allowed = [...document.querySelectorAll('[data-ouro-allow~="hard-corner"][data-ouro-allow-why], [data-ouro-allow~="all"][data-ouro-allow-why]')].filter((n) =>
    n.getAttribute("data-ouro-allow-why")!.trim(),
  );
  const canvas = document.createElement("canvas").getContext("2d", { willReadFrequently: true })!;
  const colours = new Map<string, number[]>();
  const read = (colour: string) => {
    canvas.clearRect(0, 0, 1, 1);
    // A value that is no colour leaves the last fill in place: start from none.
    canvas.fillStyle = "transparent";
    canvas.fillStyle = colour;
    canvas.fillRect(0, 0, 1, 1);
    colours.set(colour, [...canvas.getImageData(0, 0, 1, 1).data]);
    return colours.get(colour)!;
  };
  const rgba = (colour: string) => colours.get(colour) ?? read(colour);
  // The colour a fill is drawn on: the nearest opaque fill around it, or the canvas's white.
  const behind = (el: Element) => {
    for (let n = el.parentElement; n; n = n.parentElement) {
      const colour = rgba(getComputedStyle(n).backgroundColor);
      if (colour[3] === 255) return colour;
    }
    return [255, 255, 255, 255];
  };
  // Each layer of a box shadow that draws: whether it is a drop shadow (offset or blurred), not a ring or an inset.
  const shadows = (s: CSSStyleDeclaration) =>
    s.boxShadow
      .split(/,(?![^()]*\))/)
      .map((layer) => ({ lengths: (layer.match(/-?[\d.]+px/g) ?? []).map(parseFloat), layer }))
      .filter(({ lengths, layer }) => lengths.some((n) => n !== 0) && rgba(layer.replace(/-?[\d.]+px|\binset\b/g, "").trim())[3]! > 0)
      .map(({ lengths, layer }) => !/\binset\b/.test(layer) && lengths.slice(0, 3).some((n) => n !== 0));
  // Whether a box draws an edge a corner can be seen on: a fill unlike what is behind it, a border or a shadow.
  const edges = new Map<Element, boolean>();
  const paint = (el: Element, s: CSSStyleDeclaration) => {
    const fill = rgba(s.backgroundColor);
    const back = behind(el);
    edges.set(
      el,
      s.backgroundImage !== "none" ||
        (fill[3]! > 12 && Math.hypot(fill[0]! - back[0]!, fill[1]! - back[1]!, fill[2]! - back[2]!) > 3) ||
        (["Top", "Right", "Bottom", "Left"] as const).some((side) => s[`border${side}Style`] !== "none" && parseFloat(s[`border${side}Width`]) > 0 && rgba(s[`border${side}Color`])[3]! > 12) ||
        shadows(s).length > 0,
    );
    return edges.get(el)!;
  };
  const edged = (el: Element, s: CSSStyleDeclaration) => edges.get(el) ?? paint(el, s);
  const shown = (el: Element) => {
    const r = el.getBoundingClientRect();
    return r.width >= 2 && r.height >= 2 && el.checkVisibility({ opacityProperty: true, visibilityProperty: true });
  };
  const describe = (el: Element) => {
    const role = el.getAttribute("role");
    const words = (el.getAttribute("aria-label") || (el as HTMLElement).innerText).trim().replace(/\s+/g, " ");
    return `${el.tagName.toLowerCase()}${el.id ? `#${el.id}` : ""}${[...el.classList].slice(0, 3).map((c) => `.${c}`).join("")}${role ? `[role=${role}]` : ""}${words ? ` "${words.slice(0, 40)}"` : ""}`;
  };

  // A box's four corner radii as drawn (top left, top right, bottom right, bottom left): a computed radius is "6px",
  // "6px 4px" or "50%", and CSS scales the radii down together when they overrun the box.
  const radii = (el: Element, r: DOMRect) => {
    const s = getComputedStyle(el);
    const length = (value: string, size: number) => (value.endsWith("%") ? (parseFloat(value) / 100) * size : parseFloat(value));
    const raw = (["top-left", "top-right", "bottom-right", "bottom-left"] as const).map((corner) => {
      const parts = s.getPropertyValue(`border-${corner}-radius`).split(" ");
      return { x: length(parts[0]!, r.width), y: length(parts.at(-1)!, r.height) };
    });
    const [tl, tr, br, bl] = raw as [{ x: number; y: number }, { x: number; y: number }, { x: number; y: number }, { x: number; y: number }];
    const fit = Math.min(1, r.width / Math.max(1e-6, tl.x + tr.x), r.width / Math.max(1e-6, bl.x + br.x), r.height / Math.max(1e-6, tl.y + bl.y), r.height / Math.max(1e-6, tr.y + br.y));
    return raw.map(({ x, y }) => Math.min(x, y) * fit);
  };

  const root = getComputedStyle(document.documentElement);
  if (root.getPropertyValue("--radius").trim()) {
    const probe = document.createElement("div");
    probe.style.cssText = "position:absolute;visibility:hidden;width:0;height:0;border-top-left-radius:var(--radius);border-top-right-radius:calc(var(--radius) * var(--ouro-radius-scale, 1) * 0.8)";
    document.body.append(probe);
    const s = getComputedStyle(probe);
    const [radius, md] = [parseFloat(s.borderTopLeftRadius), parseFloat(s.borderTopRightRadius)];
    probe.remove();
    if (md < min - 0.5)
      issues.push({
        ref: ref(document.body),
        rule: "hard-corner",
        element: ":root --radius",
        detail: `${px(radius)}, so the md step Ouro's fields and listboxes round with draws ${px(md)}, under ${px(min)}: give the theme a --radius of ${px(min / 0.8)} or more`,
      });
  }

  const judged = [...document.body.querySelectorAll("*")].filter((el) => {
    if (!(el instanceof HTMLElement) || !shown(el) || allowed.some((n) => n.contains(el))) return false;
    const s = getComputedStyle(el);
    return (el.matches(CONTROLS) || el.matches(POPUPS) || shadows(s).some(Boolean)) && edged(el, s);
  });
  const boxes = new Map(judged.map((el) => [el, el.getBoundingClientRect()]));
  // The boxes a corner can sit in or on: the screen, whose corners are the window's, and each box around the surface,
  // below the page's own, that draws an edge or clips, with its corners as drawn.
  type Frame = { rect: DOMRect; clip: boolean; corners: number[] };
  const screen: Frame = { rect: new DOMRect(0, 0, document.documentElement.clientWidth, innerHeight), clip: true, corners: [Infinity, Infinity, Infinity, Infinity] };
  const framesOf = new Map<Element, Frame | null>();
  const frameOf = (n: Element) => {
    const s = getComputedStyle(n);
    const clip = s.overflowX !== "visible" || s.clipPath !== "none";
    const rect = n.getBoundingClientRect();
    framesOf.set(n, clip || edged(n, s) ? { rect, clip, corners: radii(n, rect) } : null);
    return framesOf.get(n)!;
  };
  const near = (a: number, b: number) => Math.abs(a - b) <= 1;
  const overlap = (a0: number, a1: number, b0: number, b1: number) => Math.min(a1, b1) - Math.max(a0, b0) > 1;
  const SIDES = [["top", "left"], ["top", "right"], ["bottom", "right"], ["bottom", "left"]] as const;
  const NAMES = ["top left", "top right", "bottom right", "bottom left"];
  const kinds = new Map<string, { el: Element; detail: string; more: number }>();
  for (const el of judged) {
    const r = boxes.get(el)!;
    const frames = [screen];
    for (let n = el.parentElement; n && n !== document.body; n = n.parentElement) {
      const frame = framesOf.has(n) ? framesOf.get(n) : frameOf(n);
      if (frame) frames.push(frame);
    }
    // A surface it adjoins, edge to edge, as a joined button group's buttons do.
    const others = judged.filter((other) => other !== el).map((other) => boxes.get(other)!);
    const joined = {
      top: others.some((o) => near(r.top, o.bottom) && overlap(r.left, r.right, o.left, o.right)),
      right: others.some((o) => near(r.right, o.left) && overlap(r.top, r.bottom, o.top, o.bottom)),
      bottom: others.some((o) => near(r.bottom, o.top) && overlap(r.left, r.right, o.left, o.right)),
      left: others.some((o) => near(r.left, o.right) && overlap(r.top, r.bottom, o.top, o.bottom)),
    };
    // A corner in the corner of a box that clips it is drawn with that box's curve where it is rounder; a corner on just
    // one edge of a frame, or on an edge it shares with another surface, belongs to that edge.
    const corners = radii(el, r).map((own, index) => {
      const [h, v] = SIDES[index]!;
      let radius = own;
      let free = !joined[h] && !joined[v];
      for (const { rect, clip, corners: around } of frames) {
        const [onH, onV] = [near(r[h], rect[h]), near(r[v], rect[v])];
        if (onH && onV && clip) radius = Math.max(radius, around[index]!);
        else if (onH !== onV) free = false;
      }
      return { name: NAMES[index]!, free, radius };
    });
    const need = Math.min(min, Math.min(r.width, r.height) / 4);
    const hard = corners.filter((corner) => corner.free && corner.radius < need - 0.5);
    if (!hard.length) continue;
    const radius = Math.min(...hard.map((corner) => corner.radius));
    const what = el.matches(POPUPS) ? "popup" : el.matches(CONTROLS) ? "control" : "raised surface";
    const where = hard.length === 4 ? "its corners" : hard.map((corner) => corner.name).join(", ");
    const kind = `${el.tagName}|${el.getAttribute("role")}|${[...el.classList].sort().join(" ")}|${px(radius)}`;
    const seen = kinds.get(kind);
    if (seen) seen.more++;
    else kinds.set(kind, { el, more: 0, detail: `${where} ${px(radius)} on a ${Math.round(r.width)}×${Math.round(r.height)} ${what}, under the ${px(need)} a rounded theme draws` });
  }
  for (const { el, detail, more } of kinds.values())
    issues.push({ ref: ref(el), rule: "hard-corner", element: describe(el), detail: `${detail}${more ? `, and ${more} more like it` : ""}: round it on the theme's radius steps (rounded-ouro-*)` });
  return issues;
}
