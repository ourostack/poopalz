export { findCornerIssues, findFocusRingIssues };
export type { CornerOptions };

import type { PageIssue } from "./size-check.ts";

interface CornerOptions {
  /** The native window's corner radius in CSS pixels, when its edge is outside the page. */
  windowRadius?: number;
  /** The native window's bounds in viewport CSS pixels; defaults to the viewport itself. */
  windowBounds?: { x: number; y: number; width: number; height: number };
  /**
   * How far the native window extends beyond each viewport edge in CSS pixels.
   * @claim "How far the native window extends beyond each viewport edge" scripts/check/check-corners.test.mts verify:testExists(scripts/check/check-corners.test.mts::corners-nest resolves native window insets at each viewport size)
   */
  windowInsets?: { top: number; right: number; bottom: number; left: number };
}

// Runs in the page: the runner serializes this function into page.evaluate.
function findCornerIssues({ windowRadius, windowBounds, windowInsets }: CornerOptions = {}): PageIssue[] {
  if (windowRadius !== undefined && (!Number.isFinite(windowRadius) || windowRadius < 0)) {
    throw new Error("windowRadius takes a non-negative number of CSS pixels");
  }
  if ((windowBounds !== undefined || windowInsets !== undefined) && windowRadius === undefined) {
    throw new Error("windowBounds and windowInsets require windowRadius");
  }
  if (windowBounds !== undefined && windowInsets !== undefined) throw new Error("pass windowBounds or windowInsets, not both");
  if (windowBounds !== undefined && (
    typeof windowBounds !== "object" || windowBounds === null || Array.isArray(windowBounds) ||
    ![windowBounds.x, windowBounds.y, windowBounds.width, windowBounds.height].every(Number.isFinite) ||
    windowBounds.width <= 0 || windowBounds.height <= 0
  )) {
    throw new Error("windowBounds takes finite x and y and positive width and height in viewport CSS pixels");
  }
  if (windowInsets !== undefined && (
    typeof windowInsets !== "object" || windowInsets === null || Array.isArray(windowInsets) ||
    ![windowInsets.top, windowInsets.right, windowInsets.bottom, windowInsets.left].every((value) => Number.isFinite(value) && value >= 0)
  )) {
    throw new Error("windowInsets takes non-negative top, right, bottom and left in CSS pixels");
  }
  if (windowBounds && (windowBounds.x > 1 || windowBounds.y > 1 || windowBounds.x + windowBounds.width < innerWidth - 1 || windowBounds.y + windowBounds.height < innerHeight - 1)) {
    throw new Error("native window bounds must contain the viewport; use windowInsets for a sweep of sizes");
  }
  type Corner = { name: string; key: string; x: number; y: number; squircle: boolean; round?: boolean; cutout?: boolean; inverse?: boolean; cutoutMismatch?: boolean; clippingCorners?: Corner[] };
  type Surface = { el: Element | null; rect: DOMRect; corners: Corner[] };
  const names = [
    { name: "top left", key: "tl", property: "TopLeft", shape: "top-left" },
    { name: "top right", key: "tr", property: "TopRight", shape: "top-right" },
    { name: "bottom right", key: "br", property: "BottomRight", shape: "bottom-right" },
    { name: "bottom left", key: "bl", property: "BottomLeft", shape: "bottom-left" },
  ] as const;
  const counter = window as unknown as { __ouroCheckRef?: number };
  const ref = (el: Element) => {
    counter.__ouroCheckRef = (counter.__ouroCheckRef ?? 0) + 1;
    const id = `n${counter.__ouroCheckRef}`;
    el.setAttribute("data-ouro-check-ref", `${el.getAttribute("data-ouro-check-ref") ?? ""} ${id}`.trim());
    return id;
  };
  const describe = (el: Element) => `${el.tagName.toLowerCase()}${el.id ? `#${el.id}` : ""}${el.classList.length ? `.${[...el.classList].slice(0, 3).join(".")}` : ""}`;
  const optedOut = (el: Element) => {
    for (let n: Element | null = el; n; n = n.parentElement) {
      const rules = (n.getAttribute("data-ouro-allow") ?? "").split(/\s+/);
      if ((rules.includes("corners-nest") || rules.includes("all")) && (n.getAttribute("data-ouro-allow-why") ?? "").trim()) return true;
    }
    return false;
  };
  const visible = (el: Element) => {
    if (el.closest("[hidden], template, .visually-hidden, .sr-only, details:not([open]) > :not(summary)")) return false;
    const r = el.getBoundingClientRect();
    if (r.width < 2 || r.height < 2) return false;
    for (let n: Element | null = el; n && n !== document.documentElement; n = n.parentElement) {
      const s = getComputedStyle(n);
      if (s.display === "none" || s.visibility === "hidden" || Number(s.opacity) <= 0.05) return false;
    }
    return true;
  };
  const canvas = document.createElement("canvas").getContext("2d", { willReadFrequently: true })!;
  const rgba = (colour: string) => {
    canvas.clearRect(0, 0, 1, 1);
    canvas.fillStyle = colour;
    canvas.fillRect(0, 0, 1, 1);
    return [...canvas.getImageData(0, 0, 1, 1).data];
  };
  const paintedFill = (el: Element, s: CSSStyleDeclaration) => {
    if (s.backgroundImage !== "none") return true;
    const fill = rgba(s.backgroundColor);
    if (fill[3]! > 12) {
      let behind: number[] | undefined;
      for (let n = el.parentElement; n; n = n.parentElement) {
        const ns = getComputedStyle(n);
        if (ns.backgroundImage !== "none") return true;
        const colour = rgba(ns.backgroundColor);
        if (colour[3]! >= 250) { behind = colour; break; }
      }
      if (!behind || fill[3]! < 250 || Math.hypot(fill[0]! - behind[0]!, fill[1]! - behind[1]!, fill[2]! - behind[2]!) > 3) return true;
    }
    return false;
  };
  type Side = "Top" | "Right" | "Bottom" | "Left";
  const paintedSide = (s: CSSStyleDeclaration, side: Side) =>
    s[`border${side}Style`] !== "none" && parseFloat(s[`border${side}Width`]) > 0 && rgba(s[`border${side}Color`])[3]! > 12;
  const paintedOutline = (s: CSSStyleDeclaration) =>
    s.outlineStyle !== "none" && parseFloat(s.outlineWidth) > 0 && rgba(s.outlineColor)[3]! > 12;
  const shadowPaint = new Map<string, boolean>();
  const paintedShadow = ({ boxShadow }: CSSStyleDeclaration) => {
    const cached = shadowPaint.get(boxShadow);
    if (cached !== undefined) return cached;
    const painted = boxShadow.split(/,(?![^()]*\))/).some((shadow) => {
      const lengths = /-?(?:\d*\.?\d+)px/g;
      if (!shadow.match(lengths)?.some((length) => parseFloat(length) !== 0)) return false;
      const colour = shadow.replace(lengths, "").replace(/\binset\b/g, "").trim();
      return rgba(colour)[3]! > 0;
    });
    shadowPaint.set(boxShadow, painted);
    return painted;
  };
  const paintedEffect = (s: CSSStyleDeclaration) => paintedOutline(s) || paintedShadow(s);
  const paintedBox = (el: Element) => {
    const s = getComputedStyle(el);
    return paintedFill(el, s) || (["Top", "Right", "Bottom", "Left"] as const).some((side) => paintedSide(s, side)) || paintedEffect(s);
  };
  const painted = (el: Element) =>
    paintedBox(el) || el.matches("video, canvas") || (el instanceof HTMLImageElement && el.complete && el.naturalWidth > 0 && el.naturalHeight > 0);
  type CornerPaint = boolean | "cross-origin" | "position";
  const imagePaint = new Map<HTMLImageElement, CornerPaint[]>();
  const imageCorners = (image: HTMLImageElement): CornerPaint[] => {
    const style = getComputedStyle(image);
    const left = parseFloat(style.borderLeftWidth) + parseFloat(style.paddingLeft);
    const right = parseFloat(style.borderRightWidth) + parseFloat(style.paddingRight);
    const top = parseFloat(style.borderTopWidth) + parseFloat(style.paddingTop);
    const bottom = parseFloat(style.borderBottomWidth) + parseFloat(style.paddingBottom);
    const width = image.offsetWidth;
    const height = image.offsetHeight;
    const contentWidth = Math.max(0, width - left - right);
    const contentHeight = Math.max(0, height - top - bottom);
    const naturalWidth = image.naturalWidth;
    const naturalHeight = image.naturalHeight;
    const contain = Math.min(contentWidth / naturalWidth, contentHeight / naturalHeight);
    const cover = Math.max(contentWidth / naturalWidth, contentHeight / naturalHeight);
    const scale = style.objectFit === "cover" ? cover : style.objectFit === "contain" ? contain :
      style.objectFit === "scale-down" ? Math.min(1, contain) : 1;
    const drawnWidth = style.objectFit === "fill" ? contentWidth : naturalWidth * scale;
    const drawnHeight = style.objectFit === "fill" ? contentHeight : naturalHeight * scale;
    const position = document.createElement("div").style;
    position.backgroundPosition = style.objectPosition;
    const offset = (value: string, free: number): number | null => {
      if (value === "left" || value === "top") return 0;
      if (value === "right" || value === "bottom") return free;
      if (value === "center") return free / 2;
      const edge = /^(left|right|top|bottom)\s+(.+)$/.exec(value);
      if (edge) {
        const distance = offset(edge[2]!, free);
        return distance === null ? null : /right|bottom/.test(edge[1]!) ? free - distance : distance;
      }
      const expression = value.replace(/^calc\((.*)\)$/, "$1");
      const terms = expression.match(/[+-]?\s*(?:\d+\.?\d*|\.\d+)(?:px|%)/g);
      if (!terms || expression.replace(/[+-]?\s*(?:\d+\.?\d*|\.\d+)(?:px|%)/g, "").trim()) return null;
      return terms.reduce((sum, term) => sum + parseFloat(term.replace(/\s/g, "")) * (term.endsWith("%") ? free / 100 : 1), 0);
    };
    const x = offset(position.backgroundPositionX, contentWidth - drawnWidth);
    const y = offset(position.backgroundPositionY, contentHeight - drawnHeight);
    const pen = document.createElement("canvas").getContext("2d", { willReadFrequently: true })!;
    const corners: CornerPaint[] = [[0.5, 0.5], [width - 0.5, 0.5], [width - 0.5, height - 0.5], [0.5, height - 0.5]].map(([px, py]): CornerPaint => {
      const localX = px! - left;
      const localY = py! - top;
      if (localX < 0 || localY < 0 || localX >= contentWidth || localY >= contentHeight) return false;
      if (x === null || y === null) return "position";
      const sourceX = (localX - x) * naturalWidth / drawnWidth;
      const sourceY = (localY - y) * naturalHeight / drawnHeight;
      if (sourceX < 0 || sourceY < 0 || sourceX >= naturalWidth || sourceY >= naturalHeight) return false;
      try {
        pen.clearRect(0, 0, 1, 1);
        pen.drawImage(image, Math.floor(sourceX), Math.floor(sourceY), 1, 1, 0, 0, 1, 1);
        return pen.getImageData(0, 0, 1, 1).data[3]! > 12;
      } catch (error) {
        if (error instanceof DOMException && error.name === "SecurityError") return "cross-origin";
        throw error;
      }
    });
    return corners;
  };
  const paintedCorner = (surface: Surface, index: number): CornerPaint => {
    const el = surface.el;
    if (!el) return true;
    const s = getComputedStyle(el);
    const horizontal = index === 0 || index === 3 ? "Left" : "Right";
    const vertical = index < 2 ? "Top" : "Bottom";
    if (paintedFill(el, s) || paintedSide(s, horizontal) || paintedSide(s, vertical) || paintedEffect(s) || el.matches("video, canvas")) return true;
    if (!(el instanceof HTMLImageElement)) return false;
    let corners = imagePaint.get(el);
    if (!corners) {
      corners = imageCorners(el);
      imagePaint.set(el, corners);
    }
    return corners[index]!;
  };
  const surface = (el: Element): Surface => {
    const rect = el.getBoundingClientRect();
    const s = getComputedStyle(el);
    const html = el as HTMLElement;
    const sx = html.offsetWidth ? rect.width / html.offsetWidth : 1;
    const sy = html.offsetHeight ? rect.height / html.offsetHeight : 1;
    const length = (value: string, dimension: number, scale: number) => value.endsWith("%") ? (parseFloat(value) / 100) * dimension : (parseFloat(value) || 0) * scale;
    const shadowOnly = s.boxShadow !== "none" && !paintedFill(el, s) && !paintedOutline(s) &&
      !(["Top", "Right", "Bottom", "Left"] as const).some((side) => paintedSide(s, side)) && !el.matches("img, video, canvas");
    const corners = names.map(({ name, key, property, shape }) => {
      const token = `--sq-${key}`;
      let fallback = s.getPropertyValue(token).trim();
      const parent = el.parentElement;
      if (parseFloat(fallback) > 0 && parent && "style" in parent && parent.style instanceof CSSStyleDeclaration &&
        getComputedStyle(parent).getPropertyValue(token).trim() === fallback) {
        const original = parent.getAttribute("style");
        const normalized = parent.style.cssText;
        const value = parent.style.getPropertyValue(token);
        const priority = parent.style.getPropertyPriority(token);
        try {
          parent.style.setProperty(token, "0px", "important");
          if (getComputedStyle(el).getPropertyValue(token).trim() !== fallback) fallback = "";
        } finally {
          if (value) parent.style.setProperty(token, value, priority);
          else parent.style.removeProperty(token);
          if (parent.getAttribute("style") !== original && parent.style.cssText === normalized) {
            if (original === null) parent.removeAttribute("style");
            else parent.setAttribute("style", original);
          }
        }
      }
      const parts = (parseFloat(fallback) > 0 ? fallback : s[`border${property}Radius`]).trim().split(/\s+/);
      const x = length(parts[0]!, rect.width, sx);
      const y = length(parts[1] ?? parts[0]!, rect.height, sy);
      const native = s.getPropertyValue(`corner-${shape}-shape`).trim();
      const border = s[`border${property}Radius`].trim().split(/\s+/);
      // The fallback's rounded shadow envelope can anchor a descendant's clipping curve.
      const shadowEnvelope = shadowOnly &&
        Math.abs(length(border[0]!, rect.width, sx) - x * 0.55) < 0.1 &&
        Math.abs(length(border[1] ?? border[0]!, rect.height, sy) - y * 0.55) < 0.1;
      const squircle = native === "squircle" || native === "superellipse(2)" || (parseFloat(fallback) > 0 && (s.clipPath !== "none" || shadowEnvelope));
      return { name, key, x, y, squircle, round: !native || native === "round" || native === "superellipse(1)" };
    });
    const [tl, tr, br, bl] = corners;
    const factor = Math.min(1, rect.width / Math.max(1, tl!.x + tr!.x), rect.width / Math.max(1, bl!.x + br!.x), rect.height / Math.max(1, tl!.y + bl!.y), rect.height / Math.max(1, tr!.y + br!.y));
    for (const corner of corners) { corner.x *= factor; corner.y *= factor; }
    return { el, rect, corners };
  };
  const surfaces = [document.documentElement, document.body, ...document.body.querySelectorAll("*")]
    .filter((el) => !el.closest("svg, script, style, template") && visible(el) && painted(el))
    .map(surface);
  const cutouts = surfaces.filter(({ el, corners }) => {
    const s = getComputedStyle(el!);
    return corners.some((corner) => corner.x >= 6 && corner.y >= 6) &&
      s.clipPath !== "none" && s.maskImage === "none" && s.backgroundImage === "none" &&
      Number(s.opacity) === 1 && s.filter === "none" && s.mixBlendMode === "normal" &&
      rgba(s.backgroundColor)[3] === 255;
  });
  for (const inner of surfaces) {
    if (!(inner.el instanceof HTMLElement) || !inner.corners.some((corner) => corner.x < 1 || corner.y < 1)) continue;
    for (const cutout of cutouts) {
      if (!(cutout.el instanceof HTMLElement) || !inner.el.contains(cutout.el) || inner === cutout) continue;
      if (![inner.rect.left - cutout.rect.left, inner.rect.top - cutout.rect.top, inner.rect.right - cutout.rect.right, inner.rect.bottom - cutout.rect.bottom].every((distance) => Math.abs(distance) < 0.5)) continue;
      const root = inner.el;
      const layer = cutout.el;
      const previous = [root, layer].map((el) => ({ el, style: el.getAttribute("style"), normalized: el.style.cssText, value: el.style.getPropertyValue("pointer-events"), priority: el.style.getPropertyPriority("pointer-events") }));
      try {
        root.style.setProperty("pointer-events", "auto", "important");
        layer.style.setProperty("pointer-events", "auto", "important");
        for (const [index, corner] of cutout.corners.entries()) {
          if (corner.x < 6 || corner.y < 6) continue;
          const left = index === 0 || index === 3;
          const top = index < 2;
          const point = (x: number, y: number) => document.elementsFromPoint(
            left ? inner.rect.left + x * corner.x : inner.rect.right - x * corner.x,
            top ? inner.rect.top + y * corner.y : inner.rect.bottom - y * corner.y,
          ).find((node) => root.contains(node));
          const outside = point(0.05, 0.05);
          const inside = point(0.5, 0.5);
          if (!outside || !layer.contains(outside) || !inside || layer.contains(inside) || !root.contains(inside)) continue;
          // Bracket the n=4 curve rather than trusting a radius the cutout may not draw.
          const x = 0.05;
          const edge = 1 - (1 - (1 - x) ** 4) ** 0.25;
          const tolerance = 0.75 / corner.y;
          const before = point(x, Math.max(0, edge - tolerance));
          const after = point(x, Math.min(1, edge + tolerance));
          const matches = Boolean(before && after && layer.contains(before) && !layer.contains(after) && root.contains(after));
          inner.corners[index] = { ...corner, squircle: matches, cutout: matches, cutoutMismatch: !matches };
          corner.squircle = matches;
          corner.inverse = matches;
        }
      } finally {
        for (const { el, style, normalized, value, priority } of previous) {
          if (value) el.style.setProperty("pointer-events", value, priority);
          else el.style.removeProperty("pointer-events");
          if (el.getAttribute("style") !== style && el.style.cssText === normalized) {
            if (style === null) el.removeAttribute("style");
            else el.setAttribute("style", style);
          }
        }
      }
    }
  }
  const nativeBounds = windowBounds ?? (windowInsets
    ? { x: -windowInsets.left, y: -windowInsets.top, width: innerWidth + windowInsets.left + windowInsets.right, height: innerHeight + windowInsets.top + windowInsets.bottom }
    : { x: 0, y: 0, width: innerWidth, height: innerHeight });
  const windowSurface: Surface | null = windowRadius === undefined ? null : {
    el: null,
    rect: new DOMRect(nativeBounds.x, nativeBounds.y, nativeBounds.width, nativeBounds.height),
    corners: names.map(({ name, key }) => ({ name, key, x: windowRadius, y: windowRadius, squircle: true })),
  };
  const cutoutOwners = surfaces.filter((surface) => surface.corners.some((corner) => corner.cutout));
  const clippedCorner = (inner: Surface, outer: Surface, index: number) => {
    if (outer.el && !outer.el.contains(inner.el!)) return false;
    const i = inner.rect;
    const o = outer.rect;
    const horizontal = index === 0 || index === 3 ? i.left - o.left : o.right - i.right;
    const vertical = index < 2 ? i.top - o.top : o.bottom - i.bottom;
    if (Math.abs(horizontal) > 1 || Math.abs(vertical) > 1) return false;
    if (outer.el) {
      const outside = getComputedStyle(outer.el);
      const covered = cutoutOwners.some((owner) => {
        if (!owner.corners[index]!.cutout || !owner.el?.contains(inner.el!) || owner === inner) return false;
        const horizontal = index === 0 || index === 3 ? i.left - owner.rect.left : owner.rect.right - i.right;
        const vertical = index < 2 ? i.top - owner.rect.top : owner.rect.bottom - i.bottom;
        return Math.abs(horizontal) <= 1 && Math.abs(vertical) <= 1;
      });
      if (!covered && !(/hidden|clip/.test(outside.overflowX) && /hidden|clip/.test(outside.overflowY)) && outside.clipPath === "none") return false;
    }
    const own = getComputedStyle(inner.el!);
    const horizontalSide = index === 0 || index === 3 ? "Left" : "Right";
    const verticalSide = index < 2 ? "Top" : "Bottom";
    const shadowCovered = !paintedShadow(own) || (
      !/\binset\b/.test(own.boxShadow) && own.backgroundImage === "none" &&
      rgba(own.backgroundColor)[3] === 255 && Number(own.opacity) === 1
    );
    return shadowCovered && !paintedOutline(own) && !paintedSide(own, horizontalSide) && !paintedSide(own, verticalSide);
  };
  // An unpainted clip can supply the visible corner; keep intersecting curves when neither contains the other.
  const dominates = (a: Corner, b: Corner): boolean => {
    if (b.x === 0 || b.y === 0) return true;
    if (a.x < b.x || a.y < b.y) return false;
    if (a.cutoutMismatch || b.cutoutMismatch) return false;
    if ((!a.squircle && !a.round) || (!b.squircle && !b.round)) return false;
    if (a.squircle === b.squircle || !a.squircle) return true;
    // Monotone interval bounds prove containment of the squircle by the circular corner.
    const terms = (t: number) => [
      Math.max(0, 1 - a.x * (1 - t) / b.x) ** 2,
      Math.max(0, 1 - a.y * (1 - (1 - t ** 4) ** 0.25) / b.y) ** 2,
    ];
    const pending = [[0, 1, 0]];
    while (pending.length) {
      const [lo, hi, depth] = pending.pop()!;
      if (terms(hi!)[0]! + terms(lo!)[1]! <= 1 + 1e-10) continue;
      const mid = (lo! + hi!) / 2;
      if (terms(mid).reduce((sum, value) => sum + value, 0) > 1 + 1e-10 || depth! >= 16) return false;
      pending.push([lo!, mid, depth! + 1], [mid, hi!, depth! + 1]);
    }
    return true;
  };
  const surfaceByElement = new Map(surfaces.map((surface) => [surface.el, surface]));
  const clips = new Map<Element, Surface>();
  const effectiveCorner = (inner: Surface, index: number): Corner => {
    let corners = [inner.corners[index]!];
    for (let el = inner.el!.parentElement; el; el = el.parentElement) {
      if (surfaceByElement.has(el)) continue;
      let clip = clips.get(el);
      if (!clip) { clip = surface(el); clips.set(el, clip); }
      if (!clippedCorner(inner, clip, index)) continue;
      const corner = clip.corners[index]!;
      if (corner.x === 0 || corner.y === 0 || corners.some((own) => dominates(own, corner))) continue;
      corners = corners.filter((own) => !dominates(corner, own));
      corners.push(corner);
    }
    return corners.length === 1 ? corners[0]! : { ...corners[0]!, clippingCorners: corners };
  };
  const issues: PageIssue[] = [];
  for (const inner of surfaces) {
    if (optedOut(inner.el!)) continue;
    const i = inner.rect;
    const roundAction = inner.el!.matches('button, [role="button"]') && Math.abs(i.width - i.height) < 1 &&
      inner.corners.every((corner) => corner.round && !corner.squircle &&
        Math.abs(corner.x - i.width / 2) < 1 && Math.abs(corner.y - i.height / 2) < 1);
    const outers = [...surfaces, ...(windowSurface ? [windowSurface] : [])]
      .filter((outer) => {
        if (outer === inner || (outer.el && optedOut(outer.el))) return false;
        // A round sibling action over a picture is not the picture's inset surface.
        if (roundAction && outer.el && !outer.el.contains(inner.el!)) return false;
        const o = outer.rect;
        return i.left >= o.left - 1 && i.top >= o.top - 1 && i.right <= o.right + 1 && i.bottom <= o.bottom + 1 &&
          (outer.el === null || o.width > i.width + 0.5 || o.height > i.height + 0.5 || (outer.el.contains(inner.el!) && !inner.el!.contains(outer.el)));
      })
      .sort((a, b) => a.rect.width * a.rect.height - b.rect.width * b.rect.height);
    const failures = new Map<Surface, string[]>();
    for (const index of inner.corners.keys()) {
      const corner = effectiveCorner(inner, index);
      for (const outer of outers) {
        const o = outer.rect;
        const oc = outer.corners[index]!;
        if (oc.inverse || Math.min(oc.x, oc.y) < 6 || oc.x >= o.width / 2 - 0.5 || oc.y >= o.height / 2 - 0.5) continue;
        const left = index === 0 || index === 3;
        const top = index < 2;
        const dx = left ? i.left - o.left : o.right - i.right;
        const dy = top ? i.top - o.top : o.bottom - i.bottom;
        if (dx < -1 || dy < -1 || dx >= oc.x / 2 || dy >= oc.y / 2) continue;
        // A small box well inside the curve is content, not a nested corner.
        const exponent = oc.squircle ? 4 : 2;
        const norm = ((1 - Math.max(0, dx) / oc.x) ** exponent + (1 - Math.max(0, dy) / oc.y) ** exponent) ** (1 / exponent);
        const distanceInside = norm < 1 ? (1 / norm - 1) * Math.hypot(oc.x - dx, oc.y - dy) : 0;
        if (distanceInside > 5) continue;
        if (clippedCorner(inner, outer, index) && dominates(oc, corner)) break;
        const innerPaint = paintedCorner(inner, index);
        if (innerPaint === false) break;
        const outerPaint = paintedCorner(outer, index);
        if (outerPaint === false) continue;
        const wantX = Math.max(0, oc.x - Math.max(0, dx));
        const wantY = Math.max(0, oc.y - Math.max(0, dy));
        const wrongRadius = Math.abs(corner.x - wantX) > 1 || Math.abs(corner.y - wantY) > 1;
        const clipMismatch = corner.clippingCorners?.some((part) => !part.squircle || Math.abs(part.x - wantX) > 1 || Math.abs(part.y - wantY) > 1);
        if (wrongRadius || !corner.squircle || !oc.squircle || clipMismatch) {
          const actual = Math.abs(corner.x - corner.y) < 0.5 ? `${Math.round(corner.x)}px` : `${Math.round(corner.x)}x${Math.round(corner.y)}px`;
          const expected = Math.abs(wantX - wantY) < 0.5 ? `${Math.round(wantX)}px` : `${Math.round(wantX)}x${Math.round(wantY)}px`;
          const shape = clipMismatch ? "; the visible corner combines incompatible clipping curves" : corner.cutoutMismatch ? "; the painted cutout does not match its stated squircle radius" : !oc.squircle || !corner.squircle ? "; both corners must be squircles" : "";
          const details = failures.get(outer) ?? [];
          const unknown = typeof innerPaint === "string" ? innerPaint : typeof outerPaint === "string" ? outerPaint : null;
          details.push(unknown === "cross-origin"
            ? `${corner.name}: cannot inspect the image's painted corner; serve the image with CORS and set crossorigin`
            : unknown === "position"
              ? `${corner.name}: cannot resolve the image's object-position to inspect its painted corner`
              : `${corner.name}: ${actual}, expected ${expected}${shape}`);
          failures.set(outer, details);
        }
        break;
      }
    }
    for (const [outer, details] of failures) {
      issues.push({
        ref: ref(inner.el!),
        rule: "corners-nest",
        element: `${describe(inner.el!)} in ${outer.el ? describe(outer.el) : "the native window"}`,
        detail: `${details.join("; ")}: use the outer radius less the inset`,
      });
    }
  }
  return issues;
}

/**
 * Focuses the page's controls the way a keyboard does and checks their focus rings against the corners around them. A browser draws an
 * outline's outer curve at the element's radius plus the outline's offset and width, so the ring is concentric with the
 * element by construction; what breaks it is a clip. The ring is reported when the element's own clip-path (a squircle
 * fallback's) cuts it, or when an ancestor that clips (overflow other than visible, or a clip-path) cuts its sides or its
 * rounded corner. Reported as `ring-nest`; waive one with `data-ouro-allow="ring-nest"` and a `data-ouro-allow-why`.
 * Focus returns to where it was, and the controls keep their own outline and transition.
 */
// Runs in the page: the runner serializes this function into page.evaluate.
function findFocusRingIssues(): PageIssue[] {
  const issues: PageIssue[] = [];
  const counter = window as unknown as { __ouroCheckRef?: number };
  const ref = (el: Element) => {
    counter.__ouroCheckRef = (counter.__ouroCheckRef ?? 0) + 1;
    const id = `n${counter.__ouroCheckRef}`;
    el.setAttribute("data-ouro-check-ref", `${el.getAttribute("data-ouro-check-ref") ?? ""} ${id}`.trim());
    return id;
  };
  const describe = (el: Element) => `${el.tagName.toLowerCase()}${el.id ? `#${el.id}` : ""}${el.classList.length ? `.${[...el.classList].slice(0, 3).join(".")}` : ""}`;
  const optedOut = (el: Element) => {
    for (let n: Element | null = el; n; n = n.parentElement) {
      const rules = (n.getAttribute("data-ouro-allow") ?? "").split(/\s+/);
      if ((rules.includes("ring-nest") || rules.includes("all")) && (n.getAttribute("data-ouro-allow-why") ?? "").trim()) return true;
    }
    return false;
  };
  const shown = (el: Element) => {
    if (el.closest("[hidden], template, .visually-hidden, .sr-only, [inert], details:not([open]) > :not(summary)")) return false;
    const r = el.getBoundingClientRect();
    if (r.width < 2 || r.height < 2) return false;
    for (let n: Element | null = el; n && n !== document.documentElement; n = n.parentElement) {
      const s = getComputedStyle(n);
      if (s.display === "none" || s.visibility === "hidden" || Number(s.opacity) <= 0.05) return false;
      if (n === el && s.clipPath === "inset(50%)") return false;
    }
    return true;
  };
  const px = (value: string) => parseFloat(value) || 0;
  // A computed radius is "6px 6px", "50%" or "9999px 9999px": its two radii, before the box scales them down to fit.
  const radii = (s: CSSStyleDeclaration, width: number, height: number) => {
    const sides = ["TopLeft", "TopRight", "BottomRight", "BottomLeft"] as const;
    const raw = sides.map((side) => {
      const [x, y = x] = s.getPropertyValue(`border-${side.replace(/[A-Z]/g, (c, i) => (i ? "-" : "") + c.toLowerCase())}-radius`).split(" ") as [string, string?];
      return { x: x.endsWith("%") ? (parseFloat(x) / 100) * width : px(x), y: y.endsWith("%") ? (parseFloat(y) / 100) * height : px(y) };
    });
    const f = Math.min(1,
      width / Math.max(1e-6, raw[0]!.x + raw[1]!.x), width / Math.max(1e-6, raw[3]!.x + raw[2]!.x),
      height / Math.max(1e-6, raw[0]!.y + raw[3]!.y), height / Math.max(1e-6, raw[1]!.y + raw[2]!.y));
    return raw.map((r) => ({ x: r.x * f, y: r.y * f }));
  };
  const exponent = (s: CSSStyleDeclaration) => (/squircle|superellipse\(2\)/.test(s.getPropertyValue("corner-shape")) ? 4 : 2);
  const clips = (s: CSSStyleDeclaration) => s.overflowX !== "visible" || s.overflowY !== "visible" || s.clipPath !== "none";
  const controls = [...document.querySelectorAll<HTMLElement>(
    'a[href], button, input:not([type="hidden"]), select, textarea, summary, [tabindex]:not([tabindex="-1"]), [contenteditable="true"]',
  )].filter((el) => !(el as HTMLButtonElement).disabled && shown(el) && !optedOut(el)).slice(0, 400);
  const before = document.activeElement as HTMLElement | null;
  const seen = new Set<string>();
  for (const el of controls) {
    const quiet = [el.style.getPropertyValue("transition"), el.style.getPropertyPriority("transition")] as const;
    el.style.setProperty("transition", "none", "important");
    try {
      el.focus({ focusVisible: true, preventScroll: true } as FocusOptions);
      if (document.activeElement !== el) continue;
      const s = getComputedStyle(el);
      const width = px(s.outlineWidth);
      if (s.outlineStyle === "none" || width <= 0) continue;
      const grow = width + px(s.outlineOffset);
      if (grow <= 0) continue;
      const box = el.getBoundingClientRect();
      const ring = { left: box.left - grow, top: box.top - grow, right: box.right + grow, bottom: box.bottom + grow };
      const own = radii(s, box.width, box.height).map((r) => ({ x: r.x > 0 ? r.x + grow : 0, y: r.y > 0 ? r.y + grow : 0 }));
      const ringN = exponent(s);
      const problems: string[] = [];
      if (s.clipPath !== "none") problems.push(`its own clip-path cuts the ${Math.round(grow * 10) / 10}px ring off at the element's edge`);
      for (let a = el.parentElement; a && a !== document.body && a !== document.documentElement; a = a.parentElement) {
        const as = getComputedStyle(a);
        if (!clips(as) || (a as HTMLElement).dataset?.ouroAllow) continue;
        const r = a.getBoundingClientRect();
        const bw = { t: px(as.borderTopWidth), r: px(as.borderRightWidth), b: px(as.borderBottomWidth), l: px(as.borderLeftWidth) };
        // overflow clips at the padding box; a clip-path is taken at the border box, where a squircle fallback draws its curve.
        const byPath = as.clipPath !== "none" && as.overflowX === "visible" && as.overflowY === "visible";
        const clip = byPath ? { left: r.left, top: r.top, right: r.right, bottom: r.bottom } : { left: r.left + bw.l, top: r.top + bw.t, right: r.right - bw.r, bottom: r.bottom - bw.b };
        const inside = box.left >= clip.left - 0.5 && box.top >= clip.top - 0.5 && box.right <= clip.right + 0.5 && box.bottom <= clip.bottom + 0.5;
        // A control scrolled partly out of its scroller is cut by the scroll, not by the ring's size.
        if (!inside) continue;
        const cuts = [
          ["left", clip.left - ring.left], ["top", clip.top - ring.top], ["right", ring.right - clip.right], ["bottom", ring.bottom - clip.bottom],
        ].filter(([, by]) => (by as number) > 0.5);
        if (cuts.length) {
          problems.push(`${cuts.map(([side, by]) => `${side} by ${Math.round((by as number) * 10) / 10}px`).join(", ")}: ${describe(a)} clips the ring`);
          continue;
        }
        const ar = radii(as, r.width, r.height).map((v, i) => ({ x: Math.max(0, v.x - (i === 0 || i === 3 ? bw.l : bw.r) * (byPath ? 0 : 1)), y: Math.max(0, v.y - (i < 2 ? bw.t : bw.b) * (byPath ? 0 : 1)) }));
        const n = exponent(as);
        const names = ["top left", "top right", "bottom right", "bottom left"];
        for (let i = 0; i < 4; i++) {
          const c = ar[i]!, o = own[i]!;
          if (c.x < 1 || c.y < 1) continue;
          const left = i === 0 || i === 3, top = i < 2;
          const cx = left ? clip.left + c.x : clip.right - c.x, cy = top ? clip.top + c.y : clip.bottom - c.y;
          const rx = o.x, ry = o.y;
          const ox = left ? ring.left + rx : ring.right - rx, oy = top ? ring.top + ry : ring.bottom - ry;
          let worst = 0;
          // Points along the ring's outer corner, tested against the clip's rounded corner.
          for (let k = 0; k <= 8; k++) {
            const t = (k / 8) * (Math.PI / 2);
            const ux = Math.cos(t) ** (2 / ringN), uy = Math.sin(t) ** (2 / ringN);
            const px_ = left ? ox - rx * ux : ox + rx * ux, py_ = top ? oy - ry * uy : oy + ry * uy;
            const inZone = left ? px_ < cx : px_ > cx;
            const inZoneY = top ? py_ < cy : py_ > cy;
            if (!inZone || !inZoneY) continue;
            const norm = ((Math.abs(px_ - cx) / c.x) ** n + (Math.abs(py_ - cy) / c.y) ** n) ** (1 / n);
            worst = Math.max(worst, (norm - 1) * Math.min(c.x, c.y));
          }
          if (worst > 0.75) problems.push(`${names[i]} corner by ${Math.round(worst * 10) / 10}px: ${describe(a)}'s rounded corner clips the ring; its radius would have to be at least the ring's ${Math.round(Math.max(rx, ry))}px plus the ring's inset`);
        }
      }
      if (problems.length && !seen.has(describe(el) + problems.join())) {
        seen.add(describe(el) + problems.join());
        issues.push({ ref: ref(el), rule: "ring-nest", element: `${describe(el)} focus ring`, detail: `${problems.join("; ")}: round the container no tighter than the ring's outer curve, or inset the control so the ring fits inside` });
      }
    } finally {
      el.blur();
      if (quiet[0]) el.style.setProperty("transition", quiet[0], quiet[1]);
      else el.style.removeProperty("transition");
    }
  }
  before?.focus({ preventScroll: true });
  return issues;
}
