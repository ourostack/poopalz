export { findSquirclePaint };
export type { PaintCapture, PaintClip, PaintSlice };

import type { PageIssue } from "./size-check.ts";

/** Which part of the page's painted surfaces to judge: `count` reports how many there are, `slice` is a part [index, parts] of them. */
interface PaintSlice { count?: boolean; slice?: [number, number]; surfaceMs?: number }
/** A rectangle in viewport CSS pixels, with its document-space origin for hosts that capture via CDP without a layout-metrics query. */
interface PaintClip { x: number; y: number; width: number; height: number; pageX?: number; pageY?: number }
/** Captures the whole rectangle as a base64 PNG or data URL, at a consistent pixel scale. */
type PaintCapture = (clip: PaintClip) => Promise<string>;

// Runs in the page. The host supplies __ouroPaintCapture, which returns a PNG of the requested viewport rectangle.
async function findSquirclePaint(options: PaintSlice = {}): Promise<PageIssue[]> {
  type Corner = { x: number; y: number; squircle: boolean };
  type Saved = { value: string; priority: string };
  type InlineElement = Element & { style: CSSStyleDeclaration };
  const capture = (window as unknown as { __ouroPaintCapture?: PaintCapture }).__ouroPaintCapture;
  if (!capture) throw new Error("squircle-paint needs a screenshot capture supplied by its host");
  // A tab the browser never paints (hidden, occluded) never runs animation frames, so a bare wait for one never ends; the
  // timer fails the scan by name, so the page is reported as unscanned rather than judged on a frame that never painted.
  // Where the scan is, so a step that stalls is named with its surface instead of the page's whole deadline.
  let at = "setup";
  // Tells the host where the scan is, so a page deadline that trips can say where it was.
  let surfaceAt = "";
  let surfaceStart = Date.now();
  let steps = 0;
  const budget = options.surfaceMs ?? 60_000;
  const mark = (where: string) => {
    at = where;
    (window as { __ouroPaintAt?: (where: string) => void }).__ouroPaintAt?.(where);
  };
  // Names the step inside a surface, so a surface that takes far longer than its neighbours is reported at the step it was in.
  const step = (what: string) => {
    steps++;
    mark(`${surfaceAt}, step ${steps}: ${what}`);
    if (Date.now() - surfaceStart > budget) throw new Error(`squircle-paint: one surface took over ${budget / 1000} s, at ${at}`);
  };
  const nextFrame = (count: number) => new Promise<void>((resolve, reject) => {
    step(`wait ${count} frame${count === 1 ? "" : "s"}`);
    let left = count;
    /* istanbul ignore next @preserve -- runs only in a tab that paints nothing, which the script test in check-corners.test.mts drives from Node */
    const dead = () => reject(new Error(`squircle-paint: no frame painted in 5 s at ${at}`));
    let timer = setTimeout(dead, 5000);
    const onFrame = () => {
      clearTimeout(timer);
      if (--left > 0) {
        timer = setTimeout(dead, 5000);
        requestAnimationFrame(onFrame);
      } else resolve();
    };
    requestAnimationFrame(onFrame);
  });
  const names = [
    { key: "tl", property: "TopLeft", shape: "top-left" },
    { key: "tr", property: "TopRight", shape: "top-right" },
    { key: "br", property: "BottomRight", shape: "bottom-right" },
    { key: "bl", property: "BottomLeft", shape: "bottom-left" },
  ] as const;
  // A computed radius can stay a math expression (`calc(0.55 * min(18px, 50%))` when it mixes a length and a percentage), so
  // its values are split outside parentheses and an expression is resolved by the engine against the corner's dimension.
  const radiusParts = (value: string) => {
    const parts: string[] = [];
    let depth = 0, start = 0;
    for (let i = 0; i <= value.length; i++) {
      const ch = value[i];
      if (ch === "(") depth++;
      else if (ch === ")") depth--;
      else if ((ch === undefined || /\s/.test(ch)) && depth === 0) {
        parts.push(value.slice(start, i));
        start = i + 1;
      }
    }
    return parts.filter(Boolean);
  };
  const resolved = new Map<string, number>();
  const radiusLength = (value: string, dimension: number) => {
    if (!value.includes("(")) return value.endsWith("%") ? parseFloat(value) * dimension / 100 : parseFloat(value) || 0;
    const key = `${value}@${dimension}`;
    let px = resolved.get(key);
    if (px === undefined) {
      const box = document.createElement("div");
      box.style.cssText = `position: absolute; visibility: hidden; width: ${dimension}px; height: 0; contain: strict;`;
      const probe = box.appendChild(document.createElement("div"));
      probe.style.width = value;
      document.documentElement.appendChild(box);
      // The probe is a block in a box of known width, so its computed width is a length in px even when the value is invalid.
      px = parseFloat(getComputedStyle(probe).width);
      box.remove();
      resolved.set(key, px);
    }
    return px;
  };
  const counter = window as unknown as { __ouroCheckRef?: number };
  const nextRef = () => counter.__ouroCheckRef = (counter.__ouroCheckRef ?? 0) + 1;
  const ref = (el: Element) => {
    const id = `p${nextRef()}`;
    el.setAttribute("data-ouro-check-ref", `${el.getAttribute("data-ouro-check-ref") ?? ""} ${id}`.trim());
    return id;
  };
  const describe = (el: Element) => `${el.tagName.toLowerCase()}${el.id ? `#${el.id}` : ""}${el.classList.length ? `.${[...el.classList].slice(0, 3).join(".")}` : ""}`;
  const optedOut = (el: Element) => {
    for (let n: Element | null = el; n; n = n.parentElement) {
      const rules = (n.getAttribute("data-ouro-allow") ?? "").split(/\s+/);
      if ((rules.includes("squircle-paint") || rules.includes("all")) && (n.getAttribute("data-ouro-allow-why") ?? "").trim()) return true;
    }
    return false;
  };
  const visible = (el: Element) => {
    if (el.closest("[hidden], template, .visually-hidden, .sr-only, details:not([open]) > :not(summary)")) return false;
    for (let n: Element | null = el; n && n !== document.documentElement; n = n.parentElement) {
      const style = getComputedStyle(n);
      if (style.display === "none" || style.visibility === "hidden" || Number(style.opacity) === 0) return false;
    }
    return true;
  };
  const dimensions = (el: HTMLElement, style = getComputedStyle(el)) => {
    const length = (value: string) => parseFloat(value) || 0;
    const inset = style.boxSizing === "border-box" ? [0, 0] : [
      length(style.paddingLeft) + length(style.paddingRight) + length(style.borderLeftWidth) + length(style.borderRightWidth),
      length(style.paddingTop) + length(style.paddingBottom) + length(style.borderTopWidth) + length(style.borderBottomWidth),
    ];
    return {
      width: style.width.endsWith("px") ? length(style.width) + inset[0]! : el.offsetWidth,
      height: style.height.endsWith("px") ? length(style.height) + inset[1]! : el.offsetHeight,
    };
  };
  const geometry = (el: HTMLElement) => {
    const style = getComputedStyle(el);
    const { width, height } = dimensions(el, style);
    if (width <= 0 || height <= 0) return null;
    const length = radiusLength;
    const corners = names.map(({ key, property, shape }) => {
      const token = `--sq-${key}`;
      let fallback = style.getPropertyValue(token).trim();
      const parent = el.parentElement;
      if (parseFloat(fallback) > 0 && parent && hasInlineStyle(parent) && getComputedStyle(parent).getPropertyValue(token).trim() === fallback) {
        const original = parent.getAttribute("style");
        const normalized = parent.style.cssText;
        const previous = save(parent, token);
        try {
          parent.style.setProperty(token, "0px", "important");
          if (getComputedStyle(el).getPropertyValue(token).trim() !== fallback) fallback = "";
        } finally {
          restore(parent, token, previous);
          restoreStyle(parent, original, normalized);
        }
      }
      const fallbackRadius = length(fallback, width);
      const values = radiusParts((fallbackRadius > 0 ? fallback : style[`border${property}Radius`]).trim());
      const shapeValue = style.getPropertyValue(`corner-${shape}-shape`).trim();
      const native = shapeValue === "squircle" || shapeValue === "superellipse(2)";
      const x = length(values[0]!, width);
      const y = length(values[1] ?? values[0]!, height);
      return { x, y, squircle: (native || fallbackRadius > 0) && x > 0 && y > 0, native };
    });
    if (!corners.some((corner) => corner.squircle)) return null;
    const [tl, tr, br, bl] = corners;
    const factor = Math.min(1, width / Math.max(1, tl!.x + tr!.x), width / Math.max(1, bl!.x + br!.x), height / Math.max(1, tl!.y + bl!.y), height / Math.max(1, tr!.y + br!.y));
    for (const corner of corners) {
      corner.x *= factor;
      corner.y *= factor;
      if (!corner.squircle) corner.x = corner.y = 0;
    }
    return { width, height, corners, native: corners.filter((corner) => corner.squircle).every((corner) => corner.native) };
  };
  const notchedBadges = (el: HTMLElement, siblings: HTMLElement[], bounds: DOMRect, initial: NonNullable<ReturnType<typeof geometry>>, hasOutline: boolean) => {
    const sameBox = (rect: DOMRect) =>
      [rect.left - bounds.left, rect.top - bounds.top, rect.right - bounds.right, rect.bottom - bounds.bottom].every((distance) => Math.abs(distance) < 0.5);
    const candidates = [...el.querySelectorAll("*"), ...siblings].filter((candidate): candidate is HTMLElement => {
      if (!(candidate instanceof HTMLElement)) return false;
      const rect = candidate.getBoundingClientRect();
      if (rect.width < 2 || Math.abs(rect.width - rect.height) > 0.5 || rect.width > Math.min(bounds.width, bounds.height) / 2) return false;
      if (rect.right <= bounds.left || rect.left >= bounds.right || rect.bottom <= bounds.top || rect.top >= bounds.bottom) return false;
      if (!initial.corners.some((corner, index) => {
        if (!corner.squircle) return false;
        const width = corner.x * bounds.width / initial.width;
        const height = corner.y * bounds.height / initial.height;
        const left = index === 0 || index === 3 ? bounds.left : bounds.right - width;
        const top = index < 2 ? bounds.top : bounds.bottom - height;
        return rect.left < left + width && rect.right > left && rect.top < top + height && rect.bottom > top;
      })) return false;
      if (!visible(candidate)) return false;
      const style = getComputedStyle(candidate);
      const { width, height } = dimensions(candidate, style);
      return names.every(({ property }) => {
        const [x, y] = radiusParts(style[`border${property}Radius`]);
        const length = radiusLength;
        return length(x!, width) >= width / 2 && length(y ?? x!, height) >= height / 2;
      });
    });
    if (candidates.length === 0) return [];
    if (!hasOutline && !hasPaint(el) &&
      ![...el.querySelectorAll("*"), ...siblings].some((other) => !candidates.some((candidate) => candidate.contains(other)) && visible(other) && hasPaint(other))) return candidates;
    const surfaces = [el, ...el.querySelectorAll<HTMLElement>("*")].flatMap((surface) => {
      if (!(surface instanceof HTMLElement) || !sameBox(surface.getBoundingClientRect()) || getComputedStyle(surface).clipPath === "none") return [];
      const shape = geometry(surface);
      return shape ? [{ surface, shape }] : [];
    });
    return candidates.filter((candidate) => {
      if (siblings.includes(candidate)) return true;
      const badge = candidate.getBoundingClientRect();
      const cx = (badge.left + badge.right) / 2;
      const cy = (badge.top + badge.bottom) / 2;
      const radius = badge.width / 2 + 0.5;
      return surfaces.some(({ surface, shape }) => {
        const inside = (x: number, y: number) => {
          const localX = (x - bounds.left) * shape.width / bounds.width;
          const localY = (y - bounds.top) * shape.height / bounds.height;
          if (localX < 0 || localY < 0 || localX >= shape.width || localY >= shape.height) return false;
          return shape.corners.every((corner, index) => {
            if (!corner.squircle) return true;
            const dx = (corner.x - (index === 0 || index === 3 ? localX : shape.width - localX)) / corner.x;
            const dy = (corner.y - (index < 2 ? localY : shape.height - localY)) / corner.y;
            return dx <= 0 || dy <= 0 || dx ** 4 + dy ** 4 <= 1;
          });
        };
        const points = [[0, 0], [-1, 0], [1, 0], [0, -1], [0, 1], [-0.707, -0.707], [0.707, -0.707], [0.707, 0.707], [-0.707, 0.707]]
          .map(([x, y]) => [cx + x! * radius, cy + y! * radius] as const)
          .filter(([x, y]) => x >= 0 && y >= 0 && x < innerWidth && y < innerHeight && inside(x, y));
        if (points.length < 3) return false;
        const original = surface.getAttribute("style");
        const normalized = surface.style.cssText;
        const prior = save(surface, "pointer-events");
        try {
          surface.style.setProperty("pointer-events", "auto", "important");
          return points.every(([x, y]) => !document.elementsFromPoint(x, y).includes(surface));
        } finally {
          restore(surface, "pointer-events", prior);
          restoreStyle(surface, original, normalized);
        }
      });
    });
  };
  // Clip each layer to the ideal n=4 curve, including paint extending beyond the box.
  const clipPath = (regions: { width: number; height: number; corners: Corner[]; offsetX: number; offsetY: number }[]) => {
    const path = regions.map(({ width, height, corners, offsetX, offsetY }) => {
      const [tl, tr, br, bl] = [corners[0]!, corners[1]!, corners[2]!, corners[3]!];
      const n = (value: number) => Number(value.toFixed(4));
      const x = (value: number) => n(value + offsetX);
      const y = (value: number) => n(value + offsetY);
      const [w, h] = [width, height];
      return [
        `M ${x(0)} ${y(tl.y)}`,
        `C ${x(0)} ${y(0.55995 * tl.y)} ${x(-0.00142 * tl.x)} ${y(0.31963 * tl.y)} ${x(0.1591 * tl.x)} ${y(0.1591 * tl.y)}`,
        `C ${x(0.31963 * tl.x)} ${y(-0.00142 * tl.y)} ${x(0.55995 * tl.x)} ${y(0)} ${x(tl.x)} ${y(0)}`,
        `H ${x(w - tr.x)}`,
        `C ${x(w - 0.55995 * tr.x)} ${y(0)} ${x(w - 0.31963 * tr.x)} ${y(-0.00142 * tr.y)} ${x(w - 0.1591 * tr.x)} ${y(0.1591 * tr.y)}`,
        `C ${x(w + 0.00142 * tr.x)} ${y(0.31963 * tr.y)} ${x(w)} ${y(0.55995 * tr.y)} ${x(w)} ${y(tr.y)}`,
        `V ${y(h - br.y)}`,
        `C ${x(w)} ${y(h - 0.55995 * br.y)} ${x(w + 0.00142 * br.x)} ${y(h - 0.31963 * br.y)} ${x(w - 0.1591 * br.x)} ${y(h - 0.1591 * br.y)}`,
        `C ${x(w - 0.31963 * br.x)} ${y(h + 0.00142 * br.y)} ${x(w - 0.55995 * br.x)} ${y(h)} ${x(w - br.x)} ${y(h)}`,
        `H ${x(bl.x)}`,
        `C ${x(0.55995 * bl.x)} ${y(h)} ${x(0.31963 * bl.x)} ${y(h + 0.00142 * bl.y)} ${x(0.1591 * bl.x)} ${y(h - 0.1591 * bl.y)}`,
        `C ${x(-0.00142 * bl.x)} ${y(h - 0.31963 * bl.y)} ${x(0)} ${y(h - 0.55995 * bl.y)} ${x(0)} ${y(h - bl.y)}`,
        "Z",
      ].join(" ");
    }).join(" ");
    return `path("${path}")`;
  };
  const decoded = new Map<string, Promise<{ width: number; height: number; data: Uint8ClampedArray }>>();
  const decodePixels = async (data: string) => {
    const comma = data.indexOf(",");
    const url = data.startsWith("data:");
    const content = url ? data.slice(comma + 1) : data;
    const binary = url && !/;base64$/i.test(data.slice(0, comma))
      ? content.replace(/%([0-9a-f]{2})/gi, (_, hex: string) => String.fromCharCode(parseInt(hex, 16)))
      : atob(content);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
    let timer: ReturnType<typeof setTimeout> | undefined;
    // A decode that never settles is named with the surface instead of holding the page to its deadline.
    const lost = new Promise<never>((_, reject) => {
      /* istanbul ignore next @preserve -- fires only when the browser never settles a decode, which no test can stage */
      timer = setTimeout(() => reject(new Error(`squircle-paint: decoding a capture did not finish in 20 s at ${at}`)), 20_000);
    });
    const image = await Promise.race([createImageBitmap(new Blob([bytes], { type: "image/png" })), lost]).finally(() => clearTimeout(timer));
    const canvas = document.createElement("canvas");
    const { width, height } = image;
    try {
      canvas.width = width;
      canvas.height = height;
      const context = canvas.getContext("2d", { willReadFrequently: true });
      if (!context) throw new Error("squircle-paint needs a 2D context to decode its PNG captures");
      context.drawImage(image, 0, 0);
      return { width, height, data: context.getImageData(0, 0, width, height).data };
    } finally {
      image.close();
      canvas.width = canvas.height = 0;
    }
  };
  const pixels = (data: string) => {
    let pending = decoded.get(data);
    if (!pending) {
      pending = decodePixels(data);
      decoded.set(data, pending);
    }
    return pending;
  };
  // Promise.all rejects while the other decodes are still running, so a failed read would return with images and canvases yet to be released.
  const together = async <T extends readonly unknown[]>(work: T): Promise<{ -readonly [K in keyof T]: Awaited<T[K]> }> => {
    const done = await Promise.allSettled(work);
    const failed = done.find((result): result is PromiseRejectedResult => result.status === "rejected");
    if (failed) throw failed.reason;
    return done.map((result) => (result as PromiseFulfilledResult<unknown>).value) as { -readonly [K in keyof T]: Awaited<T[K]> };
  };
  const differences = async (actual: string, masked: string, hidden: string, solo: string | null, withoutBadges: string | null, badges: DOMRect[], clippedBadgeBackground: ((x: number, y: number) => boolean) | undefined, withoutStrokes: string | null, strokePads: { x: number; y: number }[], clip: PaintClip, rect: DOMRect, width: number, height: number, corners: Corner[], native: boolean, clipped: boolean, clippedContents: boolean, ownBorderImage: boolean, otherFragments: DOMRect[], fragmented: boolean, attributable: (x: number, y: number) => boolean, restored: string | null, withoutEffects: string | null, withoutNativePaint: string | null, roundedEffects: boolean[], clippedEffects: boolean[], withoutLines: string | null, region: PaintClip = clip) => {
    const [a, b, c, own, noBadges, noStrokes, stable, noEffects, noNativePaint, noLines] = await together([pixels(actual), pixels(masked), pixels(hidden), solo ? pixels(solo) : null, withoutBadges ? pixels(withoutBadges) : null, withoutStrokes ? pixels(withoutStrokes) : null, restored ? pixels(restored) : null, withoutEffects ? pixels(withoutEffects) : null, withoutNativePaint ? pixels(withoutNativePaint) : null, withoutLines ? pixels(withoutLines) : null]);
    if (a.width !== b.width || a.height !== b.height || a.width !== c.width || a.height !== c.height || (own && (a.width !== own.width || a.height !== own.height)) || (noBadges && (a.width !== noBadges.width || a.height !== noBadges.height)) || (noStrokes && (a.width !== noStrokes.width || a.height !== noStrokes.height)) || (stable && (a.width !== stable.width || a.height !== stable.height)) || (noEffects && (a.width !== noEffects.width || a.height !== noEffects.height)) || (noNativePaint && (a.width !== noNativePaint.width || a.height !== noNativePaint.height)) || (noLines && (a.width !== noLines.width || a.height !== noLines.height))) {
      throw new Error("squircle-paint screenshots changed size during measurement");
    }
    if (![1, window.devicePixelRatio].some((scale) =>
      Math.abs(a.width - clip.width * scale) <= 1 && Math.abs(a.height - clip.height * scale) <= 1,
    )) {
      throw new Error(`squircle-paint capture must cover the requested clip at CSS or device pixel scale: requested ${clip.width}x${clip.height} at ${window.devicePixelRatio}x, received ${a.width}x${a.height}`);
    }
    if (!fragmented && !own && a === b) return null;
    const guardX = Math.max(1, Math.ceil(a.width / clip.width * 0.75));
    const guardY = Math.max(1, Math.ceil(a.height / clip.height * 0.75));
    const regMinX = region === clip ? 0 : Math.max(0, Math.floor((region.x - clip.x) * a.width / clip.width));
    const regMaxX = region === clip ? a.width : Math.min(a.width, Math.ceil((region.x + region.width - clip.x) * a.width / clip.width));
    const regMinY = region === clip ? 0 : Math.max(0, Math.floor((region.y - clip.y) * a.height / clip.height));
    const regMaxY = region === clip ? a.height : Math.min(a.height, Math.ceil((region.y + region.height - clip.y) * a.height / clip.height));
    const difference = (first: Uint8ClampedArray, second: Uint8ClampedArray, index: number) => Math.max(
      Math.abs(first[index]! - second[index]!),
      Math.abs(first[index + 1]! - second[index + 1]!),
      Math.abs(first[index + 2]! - second[index + 2]!),
      Math.abs(first[index + 3]! - second[index + 3]!),
    );
    // Chromium paints an unfragmented box on its pixel-snapped rectangle: the origin and the far edge each round to a whole CSS pixel, before any device scale.
    const snapped = !fragmented && Math.abs(rect.width - width) < 0.01 && Math.abs(rect.height - height) < 0.01;
    const snap = (value: number) => snapped ? Math.round(value) : value;
    const box = { left: snap(rect.left), right: snap(rect.right), top: snap(rect.top), bottom: snap(rect.bottom) };
    const snappedEdge = (position: number, start: number, end: number, halfPixel: number) => {
      const edge = position < start ? start : end;
      const snapped = Math.round(edge);
      return position >= Math.min(edge, snapped) - halfPixel && position <= Math.max(edge, snapped) + halfPixel;
    };
    for (const [cornerIndex, corner] of corners.entries()) {
      if (!corner.squircle) continue;
      const left = cornerIndex === 0 || cornerIndex === 3;
      const top = cornerIndex < 2;
      const cornerX = left ? box.left + corner.x * rect.width / width : box.right - corner.x * rect.width / width;
      const cornerY = top ? box.top + corner.y * rect.height / height : box.bottom - corner.y * rect.height / height;
      const availableGuard = (radius: number) => Math.max(0, Math.floor(radius * (1 - 2 ** -0.25) - 1));
      const nearbyX = Math.min(guardX, availableGuard(corner.x * rect.width / width * a.width / clip.width));
      const nearbyY = Math.min(guardY, availableGuard(corner.y * rect.height / height * a.height / clip.height));
      const pixelX = (cornerX - clip.x) * a.width / clip.width;
      const pixelY = (cornerY - clip.y) * a.height / clip.height;
      const startX = left ? regMinX : Math.max(regMinX, Math.floor(pixelX));
      const endX = left ? Math.min(regMaxX, Math.ceil(pixelX)) : regMaxX;
      const startY = top ? regMinY : Math.max(regMinY, Math.floor(pixelY));
      const endY = top ? Math.min(regMaxY, Math.ceil(pixelY)) : regMaxY;
      let previous = new Uint8Array(Math.max(0, endX - startX));
      for (let y = startY; y < endY; y++) {
        const row = new Uint8Array(Math.max(0, endX - startX));
        for (let x = startX; x < endX; x++) {
          const index = (y * a.width + x) * 4;
          if (stable && difference(a.data, stable.data, index) >= 2) continue;
          const px = clip.x + (x + 0.5) * clip.width / a.width;
          const py = clip.y + (y + 0.5) * clip.height / a.height;
          // A fragment owns the pixels nearest it, with the partly covered ones on its edge, so a glyph leaning past one line's end is not another line's corner.
          const distance = (part: DOMRect, padX = 0, padY = 0) => Math.hypot(Math.max(part.left - padX - px, px - part.right - padX, 0), Math.max(part.top - padY - py, py - part.bottom - padY, 0));
          if (otherFragments.some((other) => distance(other, clip.width / a.width / 2, clip.height / a.height / 2) <= distance(rect))) continue;
          const dx = (left ? cornerX - px : px - cornerX) / (corner.x * rect.width / width);
          const dy = (top ? cornerY - py : py - cornerY) / (corner.y * rect.height / height);
          if (dx <= 0 || dy <= 0 || dx ** 4 + dy ** 4 <= 1) continue;
          // A pixel that intersects the curve can contain its legitimate antialiasing.
          const insideX = dx - clip.width / a.width / 2 / (corner.x * rect.width / width);
          const insideY = dy - clip.height / a.height / 2 / (corner.y * rect.height / height);
          const straddlesCurve = insideX <= 0 || insideY <= 0 || insideX ** 4 + insideY ** 4 <= 1;
          if (straddlesCurve && (!fragmented || !native)) continue;
          const outsideX = px < box.left || px >= box.right;
          const outsideY = py < box.top || py >= box.bottom;
          const outsideCorner = outsideX || outsideY;
          // The browser's native clip can antialias differently from the analytic mask.
          if (clippedContents && !outsideCorner) continue;
          const detached = px < box.left - clip.width / a.width / 2 || px >= box.right + clip.width / a.width / 2 ||
            py < box.top - clip.height / a.height / 2 || py >= box.bottom + clip.height / a.height / 2;
          if (detached && noLines && difference(a.data, noLines.data, index) >= 2 && difference(noLines.data, c.data, index) < 2) continue;
          // A separate rounded badge or detached indicator is not paint from the surface.
          if (noBadges && difference(a.data, noBadges.data, index) >= 2 && badges.some((badge) => {
            const radius = Math.min(badge.width, badge.height) / 2;
            const dx = Math.max(0, Math.abs(px - (badge.left + badge.right) / 2) - (badge.width / 2 - radius));
            const dy = Math.max(0, Math.abs(py - (badge.top + badge.bottom) / 2) - (badge.height / 2 - radius));
            // Fractional badge placement can extend the soft edge by another quarter physical pixel.
            const pixelRadius = Math.hypot(clip.width / a.width, clip.height / a.height) / 2
              + Math.max(clip.width / a.width, clip.height / a.height) / 4;
            return dx * dx + dy * dy <= (radius + pixelRadius) ** 2;
          }) && (difference(noBadges.data, c.data, index) < 2 || clippedBadgeBackground?.(px, py))) continue;
          // A pixel straddling the box edge can contain the surface's own antialiasing, even when its centre is inside.
          const edgeX = Math.min(Math.abs(px - box.left), Math.abs(px - box.right)) <= clip.width / a.width / 2 + 0.001;
          const edgeY = Math.min(Math.abs(py - box.top), Math.abs(py - box.bottom)) <= clip.height / a.height / 2 + 0.001;
          if ((outsideX && edgeX) || (outsideY && edgeY) || (own && difference(a.data, own.data, index) < 2 && (edgeX || edgeY))) continue;
          // Chromium can snap an inline fragment's painted edge to a CSS pixel beyond its fractional client rect.
          if (fragmented && own && difference(a.data, own.data, index) < 2 &&
            ((outsideX && snappedEdge(px, box.left, box.right, clip.width / a.width / 2)) ||
             (outsideY && snappedEdge(py, box.top, box.bottom, clip.height / a.height / 2)))) continue;
          const ownReference = own && !ownBorderImage && (native || outsideCorner);
          const reference = fragmented && !(native && ownReference) ? c.data : ownReference ? own.data : outsideCorner ? c.data : b.data;
          const delta = difference(a.data, reference, index);
          const behind = difference(b.data, c.data, index);
          if (delta < 2 || (!fragmented && !outsideCorner && behind > 4)) continue;
          if (straddlesCurve) {
            // A tiny inline corner may have no whole outside pixel; a flat inward neighbor distinguishes fill from antialiasing.
            const nx = x + (left ? 1 : -1);
            const ny = y + (top ? 1 : -1);
            if (nx < 0 || nx >= a.width || ny < 0 || ny >= a.height) continue;
            const neighbor = (ny * a.width + nx) * 4;
            const variation = Math.max(...[0, 1, 2, 3].map((channel) => Math.abs(a.data[index + channel]! - a.data[neighbor + channel]!)));
            if (variation > Math.max(1, delta / 4)) continue;
          }
          // A clipped fill can expose its host's enclosing-circle shadow inside the box.
          if ((outsideCorner || clippedEffects[cornerIndex] || (own && difference(a.data, own.data, index) < 2)) &&
            noEffects && roundedEffects[cornerIndex] && difference(a.data, noEffects.data, index) >= 2 && difference(noEffects.data, c.data, index) < 2) continue;
          if (own && noNativePaint && roundedEffects[cornerIndex] &&
            difference(a.data, own.data, index) >= 2 && difference(noNativePaint.data, own.data, index) < 2) continue;
          if (outsideCorner && difference(a.data, c.data, index) < 2) continue;
          if (!fragmented && outsideCorner && difference(a.data, b.data, index) < 2) continue;
          if (own && noStrokes && difference(a.data, noStrokes.data, index) >= 2 && difference(noStrokes.data, own.data, index) < 2 &&
            strokePads.some((pad) => {
              const dx = (left ? cornerX - px : px - cornerX) / (corner.x * rect.width / width + pad.x);
              const dy = (top ? cornerY - py : py - cornerY) / (corner.y * rect.height / height + pad.y);
              return dx ** 4 + dy ** 4 <= 1;
            })) continue;
          if (clipped && !fragmented && !outsideCorner) {
            let edge = false;
            for (let dy = -nearbyY; dy <= nearbyY && !edge; dy++) {
              for (let dx = -nearbyX; dx <= nearbyX; dx++) {
                const nx = x + dx;
                const ny = y + dy;
                if (nx >= 0 && nx < a.width && ny >= 0 && ny < a.height && difference(b.data, c.data, (ny * a.width + nx) * 4) > 4) {
                  edge = true;
                  break;
                }
              }
            }
            if (edge) continue;
          }
          if (outsideCorner && !attributable(px, py)) continue;
          if (delta >= 64 || (x > startX && row[x - startX - 1]) || previous[x - startX]) {
            return { corner: cornerIndex, x: Math.round(px - rect.left), y: Math.round(py - rect.top) };
          }
          row[x - startX] = 1;
        }
        previous = row;
      }
    }
    return null;
  };
  const save = (el: InlineElement, property: string): Saved => ({ value: el.style.getPropertyValue(property), priority: el.style.getPropertyPriority(property) });
  const restore = (el: InlineElement, property: string, saved: Saved) => {
    if (saved.value) el.style.setProperty(property, saved.value, saved.priority);
    else el.style.removeProperty(property);
  };
  const restoreStyle = (el: InlineElement, original: string | null, normalized: string) => {
    if (el.getAttribute("style") !== original && el.style.cssText === normalized) {
      if (original === null) el.removeAttribute("style");
      else el.setAttribute("style", original);
    }
  };
  const hasInlineStyle = (el: Element): el is InlineElement => "style" in el && el.style instanceof CSSStyleDeclaration;
  const inverseCutout = (el: HTMLElement, shape: NonNullable<ReturnType<typeof geometry>>) => {
    if (getComputedStyle(el).clipPath === "none") return false;
    const rect = el.getBoundingClientRect();
    const original = el.getAttribute("style");
    const normalized = el.style.cssText;
    const previous = save(el, "pointer-events");
    try {
      el.style.setProperty("pointer-events", "auto", "important");
      return shape.corners.some((corner, index) => {
        if (!corner.squircle) return false;
        const left = index === 0 || index === 3;
        const top = index < 2;
        const x = corner.x * rect.width / shape.width;
        const y = corner.y * rect.height / shape.height;
        const hit = (fraction: number) => {
          const px = left ? rect.left + fraction * x : rect.right - fraction * x;
          const py = top ? rect.top + fraction * y : rect.bottom - fraction * y;
          if (px < 0 || py < 0 || px >= innerWidth || py >= innerHeight) return null;
          return document.elementsFromPoint(px, py).includes(el);
        };
        return hit(0.05) === true && hit(0.5) === false;
      });
    } finally {
      restore(el, "pointer-events", previous);
      restoreStyle(el, original, normalized);
    }
  };
  const colorContext = document.createElement("canvas").getContext("2d", { willReadFrequently: true })!;
  const alpha = (color: string) => {
    colorContext.clearRect(0, 0, 1, 1);
    colorContext.fillStyle = color;
    colorContext.fillRect(0, 0, 1, 1);
    return colorContext.getImageData(0, 0, 1, 1).data[3]!;
  };
  const opaque = (color: string) => alpha(color) === 255;
  const detachedDivider = (element: Element, pseudo: CSSStyleDeclaration, bounds: DOMRect) => {
    const effects = (style: CSSStyleDeclaration) =>
      ["transform", "translate", "rotate", "scale", "offset-path", "perspective", "filter"]
        .some((property) => {
          const value = style.getPropertyValue(property);
          return value !== "" && value !== "none";
        });
    if (!(element instanceof HTMLElement) || pseudo.content !== '""' || pseudo.position !== "absolute" ||
      effects(pseudo) || pseudo.boxShadow !== "none" || pseudo.outlineStyle !== "none" ||
      pseudo.textShadow !== "none" ||
      pseudo.borderImageOutset.split(/\s+/).some((value) => parseFloat(value) > 0)) return false;
    const style = getComputedStyle(element);
    if (style.position === "static") return false;
    for (let ancestor: Element | null = element; ancestor; ancestor = ancestor.parentElement) {
      if (effects(getComputedStyle(ancestor))) return false;
    }
    const px = (value: string) => Number(value.replace(/px$/, "").replace(/^$/, "NaN"));
    const [left, top, width, height, marginLeft, marginTop] =
      [pseudo.left, pseudo.top, pseudo.width, pseudo.height, pseudo.marginLeft, pseudo.marginTop].map(px);
    const rect = element.getBoundingClientRect();
    const size = dimensions(element, style);
    if (!size.width || !size.height) return false;
    const scaleX = rect.width / size.width;
    const scaleY = rect.height / size.height;
    const extra = (values: string[]) => values.reduce((sum, value) => sum + px(value), 0);
    const x = rect.left + (px(style.borderLeftWidth) + left! + marginLeft!) * scaleX;
    const y = rect.top + (px(style.borderTopWidth) + top! + marginTop!) * scaleY;
    const w = (width! + (pseudo.boxSizing === "border-box" ? 0 : extra([pseudo.paddingLeft, pseudo.paddingRight, pseudo.borderLeftWidth, pseudo.borderRightWidth]))) * scaleX;
    const h = (height! + (pseudo.boxSizing === "border-box" ? 0 : extra([pseudo.paddingTop, pseudo.paddingBottom, pseudo.borderTopWidth, pseudo.borderBottomWidth]))) * scaleY;
    const horizontal = h > 0 && h <= 2 * scaleY && w >= bounds.width / 2 && x < bounds.right && x + w > bounds.left;
    const vertical = w > 0 && w <= 2 * scaleX && h >= bounds.height / 2 && y < bounds.bottom && y + h > bounds.top;
    return (horizontal && (y + h < bounds.top - 1 || y > bounds.bottom + 1)) ||
      (vertical && (x + w < bounds.left - 1 || x > bounds.right + 1));
  };
  const hasPaint = (element: Element, corner?: number, bounds?: DOMRect, pseudos = true) => {
    if (element.matches("img, video, canvas, svg")) return true;
    const paintedStyle = (style: CSSStyleDeclaration) => {
      if (style.backgroundImage !== "none" || style.borderImageSource !== "none" || alpha(style.backgroundColor) > 0 || style.boxShadow !== "none" ||
        (style.backdropFilter || "none") !== "none") return true;
      if (style.outlineStyle !== "none" && parseFloat(style.outlineWidth) > 0 && alpha(style.outlineColor) > 0) return true;
      const sides = corner === undefined ? ["Top", "Right", "Bottom", "Left"] as const :
        [corner < 2 ? "Top" : "Bottom", corner === 0 || corner === 3 ? "Left" : "Right"] as const;
      return sides.some((side) =>
        style[`border${side}Style`] !== "none" && parseFloat(style[`border${side}Width`]) > 0 && alpha(style[`border${side}Color`]) > 0,
      );
    };
    if (paintedStyle(getComputedStyle(element))) return true;
    return pseudos && ["::before", "::after"].some((pseudo) => {
      const style = getComputedStyle(element, pseudo);
      return style.content !== "none" && style.content !== "normal" && paintedStyle(style) &&
        (!bounds || !detachedDivider(element, style, bounds));
    });
  };
  const round = (element: HTMLElement) => {
    const style = getComputedStyle(element);
    const { width, height } = dimensions(element, style);
    const radius = Math.min(width, height) / 2;
    if (radius < 1) return false;
    const length = radiusLength;
    return names.every(({ property }) => {
      const [x, y = x] = radiusParts(style[`border${property}Radius`]);
      return length(x!, width) >= radius && length(y!, height) >= radius;
    });
  };
  const margin = 32;
  const clipOf = (rect: DOMRect): PaintClip => {
    // Screenshots round fractional clips; integral bounds keep their pixels aligned to the viewport.
    const x = Math.max(0, Math.floor(rect.left - margin));
    const y = Math.max(0, Math.floor(rect.top - margin));
    return {
      x,
      y,
      width: Math.min(Math.ceil(rect.right + margin), innerWidth) - x,
      height: Math.min(Math.ceil(rect.bottom + margin), innerHeight) - y,
      pageX: visualViewport!.pageLeft + x,
      pageY: visualViewport!.pageTop + y,
    };
  };
  const shoot = async (area: PaintClip, target: string) => {
    step("capture");
    try {
      let timer: ReturnType<typeof setTimeout> | undefined;
      // The host bounds a screenshot at 10 s; this names a capture whose reply never comes back.
      const lost = new Promise<never>((_, reject) => {
        /* istanbul ignore next @preserve -- fires only when the host's reply is lost, which no test can stage */
        timer = setTimeout(() => reject(new Error(`capture did not return in 20 s at ${at}`)), 20_000);
      });
      try {
        return await Promise.race([capture(area), lost]);
      } finally {
        clearTimeout(timer);
      }
    } catch (error) {
      throw new Error(`squircle-paint could not capture ${target}: ${error instanceof Error ? error.message.split("\n")[0] : /* istanbul ignore next @preserve -- the host's exposed function always rejects the page with an Error */ String(error)}`, { cause: error });
    }
  };
  const issues: PageIssue[] = [];
  const targets = [document.documentElement, document.body, ...document.body.querySelectorAll<HTMLElement>("*")]
    .filter((el) => !el.closest("svg, script, style, template") && !optedOut(el) && visible(el));
  const svgLayers = [...document.querySelectorAll<SVGSVGElement>("svg")].filter((svg) => visible(svg) && !optedOut(svg));
  const painted = targets.filter((el) => {
    const initial = geometry(el);
    return initial && !inverseCutout(el, initial);
  });
  if (options.count) return [{ ref: "", rule: "squircle-paint", element: "count", detail: String(painted.length) }];
  const [part, parts] = options.slice ?? [0, 1];
  const mine = painted.filter((_, index) => index % parts === part);
  // In a native squircle that paints nothing itself, a descendant that is a native squircle of its own and nests with it,
  // on its box or outside it with each corner's radius grown by its distance out (ThemePicker's tile and the chosen look's
  // ring), is judged as its own surface. While the wrapper is judged, that descendant's own fill, border and shadow are
  // cleared, so its curve is not measured against the wrapper's; what is inside it still is. A surface with paint of its
  // own keeps judging what its descendants paint over it.
  const nestedSurfaces = (el: HTMLElement, bounds: DOMRect, initial: NonNullable<ReturnType<typeof geometry>>) => {
    if (!initial.native || hasPaint(el, undefined, undefined, false)) return [];
    return [...el.querySelectorAll<HTMLElement>("*")].filter((other) => {
      if (!(other instanceof HTMLElement) || !visible(other)) return false;
      const own = geometry(other);
      if (!own?.native) return false;
      const rect = other.getBoundingClientRect();
      const out = { left: bounds.left - rect.left, top: bounds.top - rect.top, right: rect.right - bounds.right, bottom: rect.bottom - bounds.bottom };
      if (Object.values(out).some((distance) => distance < -0.5)) return false;
      const scaleX = bounds.width / initial.width;
      const scaleY = bounds.height / initial.height;
      const otherScaleX = rect.width / own.width;
      const otherScaleY = rect.height / own.height;
      return initial.corners.every((corner, index) => {
        const nested = own.corners[index]!;
        if (corner.squircle !== nested.squircle) return false;
        if (!corner.squircle) return true;
        const outX = index === 0 || index === 3 ? out.left : out.right;
        const outY = index < 2 ? out.top : out.bottom;
        return Math.abs(nested.x * otherScaleX - (corner.x * scaleX + outX)) <= 0.5 &&
          Math.abs(nested.y * otherScaleY - (corner.y * scaleY + outY)) <= 0.5;
      });
    });
  };
  const ownSurface = "data-ouro-paint-own";
  const ownSurfaceSheet = new CSSStyleSheet();
  ownSurfaceSheet.replaceSync(`[${ownSurface}] { background: none !important; border-color: transparent !important; box-shadow: none !important; outline-color: transparent !important; }`);
  const hideNested = (nested: HTMLElement[]) => {
    if (!nested.length) return () => {};
    for (const other of nested) other.setAttribute(ownSurface, "");
    document.adoptedStyleSheets = [...document.adoptedStyleSheets, ownSurfaceSheet];
    return () => {
      document.adoptedStyleSheets = document.adoptedStyleSheets.filter((sheet) => sheet !== ownSurfaceSheet);
      for (const other of nested) other.removeAttribute(ownSurface);
    };
  };
  const prepareSurface = (el: HTMLElement) => {
    const initial = geometry(el)!;
    const bounds = el.getBoundingClientRect();
    const nested = nestedSurfaces(el, bounds, initial);
    const showNested = hideNested(nested);
    try {
      const style = getComputedStyle(el);
    const transform = style.transform;
    const ownEffects = style.boxShadow !== "none" || style.outlineStyle !== "none";
    const ownBorderImage = style.borderImageSource !== "none";
    const scaleX = bounds.width / initial.width;
    const scaleY = bounds.height / initial.height;
    const inlineRects = style.display === "inline" ? [...el.getClientRects()] : [];
    const siblings = [...(el.parentElement?.children ?? [])].filter((other): other is HTMLElement => {
      if (!(other instanceof HTMLElement) || other === el || !visible(other)) return false;
      const rect = other.getBoundingClientRect();
      const otherStyle = getComputedStyle(other);
      const { width, height } = dimensions(other, otherStyle);
      if (!width || !height || otherStyle.transform !== transform) return false;
      const otherScaleX = rect.width / width;
      const otherScaleY = rect.height / height;
      const rounding = (value: string, dimension: number, scale: number) => value.endsWith("px") ? 0 : scale / dimension;
      const toleranceX = 0.01 + rounding(style.width, initial.width, scaleX) + rounding(otherStyle.width, width, otherScaleX);
      const toleranceY = 0.01 + rounding(style.height, initial.height, scaleY) + rounding(otherStyle.height, height, otherScaleY);
      if (Math.abs(otherScaleX - scaleX) > toleranceX || Math.abs(otherScaleY - scaleY) > toleranceY) return false;
      const otherRects = otherStyle.display === "inline" ? [...other.getClientRects()] : [rect];
      if (inlineRects.length > 1 && !inlineRects.some((fragment) => otherRects.some((otherFragment) =>
        otherFragment.left < fragment.right && otherFragment.right > fragment.left &&
        otherFragment.top < fragment.bottom && otherFragment.bottom > fragment.top,
      ))) return false;
      const sameBox = [rect.left - bounds.left, rect.top - bounds.top, rect.right - bounds.right, rect.bottom - bounds.bottom].every((distance) => Math.abs(distance) < 0.5);
      const otherGeometry = geometry(other);
      if (otherGeometry) {
        const sameCorners = initial.corners.every((corner, index) => {
          const otherCorner = otherGeometry.corners[index]!;
          return corner.squircle === otherCorner.squircle && Math.abs(corner.x - otherCorner.x) < 0.5 && Math.abs(corner.y - otherCorner.y) < 0.5;
        });
        if (!sameBox || sameCorners) return false;
      }
      if (sameBox) return true;
      if (rect.width > bounds.width + 0.5 || rect.height > bounds.height + 0.5) return false;
      return (inlineRects.length > 1 ? inlineRects : [bounds]).some((box) =>
        initial.corners.some((corner, index) => {
          if (!corner.squircle) return false;
          const left = index === 0 || index === 3 ? box.left : box.right - corner.x * scaleX;
          const top = index < 2 ? box.top : box.bottom - corner.y * scaleY;
          return rect.left < left + corner.x * scaleX && rect.right > left && rect.top < top + corner.y * scaleY && rect.bottom > top;
        }),
      );
    });
    const outlines = svgLayers.filter((svg) => {
      if (el.contains(svg)) return false;
      const rect = svg.getBoundingClientRect();
      const svgStyle = getComputedStyle(svg);
      const width = parseFloat(svgStyle.width);
      const height = parseFloat(svgStyle.height);
      return width > 0 && height > 0 &&
        [rect.left - bounds.left, rect.top - bounds.top, rect.right - bounds.right, rect.bottom - bounds.bottom].every((distance) => Math.abs(distance) < 0.5);
    });
    const surfaceLayers = [...el.querySelectorAll("*"), ...siblings, ...outlines].filter(visible);
    // Overflow does not clip a positioned descendant whose containing block lies outside the surface.
    const containsFixed = (start: Element | null) => {
      const properties = ["transform", "translate", "rotate", "scale", "perspective", "filter", "backdrop-filter"];
      for (let ancestor = start; ancestor; ancestor = ancestor.parentElement) {
        const computed = getComputedStyle(ancestor);
        if (properties.some((property) => {
          const value = computed.getPropertyValue(property);
          return value !== "" && value !== "none";
        }) || /\b(layout|paint|strict|content)\b/.test(computed.getPropertyValue("contain")) ||
          ["auto", "hidden"].includes(computed.getPropertyValue("content-visibility")) ||
          computed.getPropertyValue("will-change").split(",").some((value) => properties.includes(value.trim()))) return true;
        if (ancestor === el) break;
      }
      return false;
    };
    const escapesOverflow = () => [el, ...el.querySelectorAll("*")].some((source) => {
      const positions = [source === el ? "" : getComputedStyle(source).position];
      for (const pseudo of ["::before", "::after"]) {
        const computed = getComputedStyle(source, pseudo);
        if (computed.content !== "none" && computed.content !== "normal") {
          if (computed.position === "fixed" && !containsFixed(source)) return true;
          positions.push(computed.position);
        }
      }
      if (positions[0] === "fixed" && !containsFixed(source.parentElement)) return true;
      if (!positions.includes("absolute")) return false;
      for (let ancestor: Element | null = source === el ? el : source.parentElement; ancestor; ancestor = ancestor.parentElement) {
        if (getComputedStyle(ancestor).position !== "static") return false;
        if (ancestor === el) break;
      }
      return true;
    });
    const separateLayers = siblings.length > 0 || outlines.length > 0;
    const expandedClip = (style.overflowX === "clip" || style.overflowY === "clip") &&
      style.getPropertyValue("overflow-clip-margin").split(/\s+/).some((value) => parseFloat(value) > 0);
    const nativeClip = initial.native && !expandedClip && (style.overflowX !== "visible" || style.overflowY !== "visible") && !escapesOverflow();
    // Overflow clips contents, not the surface's border image.
    const clipped = (style.clipPath !== "none" || (nativeClip && !ownBorderImage)) && !separateLayers;
    const clippedContents = nativeClip && !separateLayers && !ownEffects && !ownBorderImage;
    const independent = surfaceLayers.filter((other): other is HTMLElement => {
      if (!(other instanceof HTMLElement)) return false;
      if (siblings.includes(other)) return false;
      if (geometry(other) !== null && hasPaint(other)) return true;
      const { width, height } = dimensions(other);
      return !hasPaint(el) && Math.abs(width - height) > 0.5 &&
        round(other) && (hasPaint(other) || [...other.querySelectorAll("*")].some((child) => hasPaint(child)));
    });
    const suppliesCorner = (other: Element, corner: Corner, index: number) => {
      const rect = other.getBoundingClientRect();
      if ([rect.left - bounds.left, rect.top - bounds.top, rect.right - bounds.right, rect.bottom - bounds.bottom].every((distance) => Math.abs(distance) < 0.5)) return true;
      const left = index === 0 || index === 3 ? bounds.left : bounds.right - corner.x * scaleX;
      const top = index < 2 ? bounds.top : bounds.bottom - corner.y * scaleY;
      // A small control wholly within an unpainted corner is not the wrapper's surface.
      if (el.contains(other) && rect.left >= left && rect.top >= top &&
        rect.right <= left + corner.x * scaleX && rect.bottom <= top + corner.y * scaleY) return false;
      return rect.left < left + corner.x * scaleX && rect.right > left && rect.top < top + corner.y * scaleY && rect.bottom > top;
    };
    for (const [index, corner] of initial.corners.entries()) {
      if (corner.squircle && !hasPaint(el, index, bounds) && !surfaceLayers.some((other) =>
        !independent.some((surface) => surface.contains(other)) && suppliesCorner(other, corner, index) && hasPaint(other, index, bounds),
      )) corner.squircle = false;
    }
    if (!initial.corners.some((corner) => corner.squircle)) return null;
    const strokes = outlines.flatMap((svg) => [...svg.querySelectorAll<SVGGraphicsElement>("path, rect, circle, ellipse, line, polyline, polygon, use")].flatMap((node) => {
      const stroke = getComputedStyle(node);
      const width = parseFloat(stroke.strokeWidth);
      const matrix = node.getScreenCTM();
      if (stroke.fill !== "none" || stroke.stroke === "none" || !(width > 0) || !matrix) return [];
      const nonScaling = stroke.vectorEffect === "non-scaling-stroke";
      return [{
        node,
        x: width / 2 * (nonScaling ? 1 : Math.hypot(matrix.a, matrix.c)) + 1,
        y: width / 2 * (nonScaling ? 1 : Math.hypot(matrix.b, matrix.d)) + 1,
      }];
    }));
      return { el, initial, nested, style, ownEffects, ownBorderImage, scaleX, scaleY, siblings, outlines, surfaceLayers, clipped, clippedContents, strokes };
    } finally {
      showNested();
    }
  };
  type Prepared = NonNullable<ReturnType<typeof prepareSurface>>;
  type Box = { left: number; top: number; right: number; bottom: number };
  const overlaps = (first: Box, second: Box) =>
    first.left < second.right && first.right > second.left && first.top < second.bottom && first.bottom > second.top;
  const inViewport = (rect: DOMRect) =>
    rect.width >= 1 && rect.height >= 1 && rect.left >= 0 && rect.top >= 0 && rect.right <= innerWidth && rect.bottom <= innerHeight;
  const fullyVisible = (el: HTMLElement, rect: DOMRect) => {
    if (!inViewport(rect)) return false;
    for (let parent = el.parentElement; parent && parent !== document.documentElement; parent = parent.parentElement) {
      const parentStyle = getComputedStyle(parent);
      if (parentStyle.overflowX !== "visible" || parentStyle.overflowY !== "visible") {
        const parentRect = parent.getBoundingClientRect();
        if (rect.left < parentRect.left || rect.top < parentRect.top || rect.right > parentRect.right || rect.bottom > parentRect.bottom) return false;
      }
    }
    return true;
  };
  const hasOutwardEffect = (computed: CSSStyleDeclaration) =>
    !["", "none"].includes(computed.filter) ||
    !["", "none"].includes(computed.backdropFilter) ||
    computed.boxShadow !== "none" ||
    computed.outlineStyle !== "none" ||
    !["", "none"].includes(computed.textShadow) ||
    computed.borderImageOutset.split(/\s+/).some((value) => parseFloat(value) > 0);
  const batchCandidate = (index: number, prep: Prepared) => {
    if (prep.nested.length > 0 || prep.siblings.length > 0 || prep.outlines.length > 0 || prep.ownEffects || prep.ownBorderImage) return null;
    const rect = prep.el.getBoundingClientRect();
    if (!fullyVisible(prep.el, rect)) return null;
    if (prep.style.display === "inline" && [...prep.el.getClientRects()].filter((part) => part.width >= 2 && part.height >= 2).length > 1) return null;
    const sources = [prep.el, ...prep.el.querySelectorAll("*")].filter(visible);
    const sourceRects = sources.map((source) => source.getBoundingClientRect());
    for (const source of sources) {
      const computed = getComputedStyle(source);
      if (computed.display === "list-item" || hasOutwardEffect(computed)) return null;
      for (const pseudo of ["::before", "::after"]) {
        const pseudoStyle = getComputedStyle(source, pseudo);
        if (pseudoStyle.content === "none" || pseudoStyle.content === "normal") continue;
        if (!prep.clipped || hasOutwardEffect(pseudoStyle)) return null;
      }
    }
    const paintBounds: Box = {
      left: Math.min(...sourceRects.map((box) => box.left)) - 2,
      top: Math.min(...sourceRects.map((box) => box.top)) - 2,
      right: Math.max(...sourceRects.map((box) => box.right)) + 2,
      bottom: Math.max(...sourceRects.map((box) => box.bottom)) + 2,
    };
    const clip = clipOf(rect);
    const corners = prep.initial.corners;
    const mask = clipPath([{ width: prep.initial.width, height: prep.initial.height, corners, offsetX: 0, offsetY: 0 }]);
    return { index, prep, rect, clip, sourceRects, paintBounds, corners, mask };
  };
  const done = new Uint8Array(mine.length);
  const forceSingle = new Uint8Array(mine.length);
  const prepared = new Map<number, Prepared | null>();
  const getPrepared = (index: number) => {
    if (!prepared.has(index)) prepared.set(index, prepareSurface(mine[index]!));
    return prepared.get(index)!;
  };
  const initialWindowScroll = { x: scrollX, y: scrollY };
  const savedScrollers = new Map<Element, { left: number; top: number }>();
  const recordScrollers = (el: HTMLElement) => {
    const nodes: Element[] = [];
    for (let node = el.parentElement; node; node = node.parentElement) {
      nodes.push(node);
      if (!savedScrollers.has(node)) savedScrollers.set(node, { left: node.scrollLeft, top: node.scrollTop });
    }
    return nodes;
  };
  let threw = true;
  try {
    if (mine.length > 0) {
      surfaceAt = `surface 1 of ${mine.length} (${describe(mine[0]!)})`;
      surfaceStart = Date.now();
      steps = 0;
      mark(surfaceAt);
      // Confirm once per slice that the tab is painting frames so a dead or hidden tab still fails by name.
      await nextFrame(1);
    }
    for (let position = 0; position < mine.length; position++) {
      if (done[position]) continue;
      const el = mine[position]!;
      surfaceAt = `surface ${position + 1} of ${mine.length} (${describe(el)})`;
      surfaceStart = Date.now();
      steps = 0;
      mark(surfaceAt);
      let single = getPrepared(position);
      if (!single) { done[position] = 1; continue; }
      const ancestorScrollers = recordScrollers(el);
      const scrollState = () => ancestorScrollers.map((node) => `${node.scrollLeft},${node.scrollTop}`).join(";") + `;${scrollX},${scrollY}`;
      // Batch disjoint plain surfaces currently visible together; any difference or frame drift falls back to a lone check.
      if (!forceSingle[position]) {
        const currentRect = el.getBoundingClientRect();
        if (currentRect.height <= innerHeight && currentRect.width <= innerWidth) {
          if (!fullyVisible(el, currentRect)) {
            const scrolledFrom = scrollState();
            el.scrollIntoView({ block: "center", inline: "center", behavior: "instant" });
            if (scrollState() !== scrolledFrom) {
              prepared.clear();
              await nextFrame(2);
              single = getPrepared(position)!;
            }
          }
          const first = batchCandidate(position, single);
          if (first) {
            const group = [first];
            const union: PaintClip = { ...first.clip };
            for (let next = position + 1; next < mine.length; next++) {
              if (done[next] || forceSingle[next]) continue;
              const otherEl = mine[next]!;
              const br = otherEl.getBoundingClientRect();
              if (!inViewport(br)) continue;
              const approx: Box = { left: br.left - 2, top: br.top - 2, right: br.right + 2, bottom: br.bottom + 2 };
              if (group.some((existing) => existing.prep.el.contains(otherEl) || otherEl.contains(existing.prep.el) || overlaps(approx, existing.paintBounds))) continue;
              const otherPrep = getPrepared(next);
              if (!otherPrep) { done[next] = 1; continue; }
              const candidate = batchCandidate(next, otherPrep);
              if (!candidate || group.some((existing) => overlaps(candidate.paintBounds, existing.paintBounds))) continue;
              const ux = Math.min(union.x, candidate.clip.x);
              const uy = Math.min(union.y, candidate.clip.y);
              const ur = Math.max(union.x + union.width, candidate.clip.x + candidate.clip.width);
              const ub = Math.max(union.y + union.height, candidate.clip.y + candidate.clip.height);
              group.push(candidate);
              union.x = ux;
              union.y = uy;
              union.width = ur - ux;
              union.height = ub - uy;
              union.pageX = visualViewport!.pageLeft + ux;
              union.pageY = visualViewport!.pageTop + uy;
            }
            if (group.length >= 2) {
              const savedGroup = group.map((entry) => ({
                entry,
                originalStyle: entry.prep.el.getAttribute("style"),
                normalizedStyle: entry.prep.el.style.cssText,
                clipPath: save(entry.prep.el, "clip-path"),
                transition: save(entry.prep.el, "transition"),
              }));
              try {
                for (const item of savedGroup) item.entry.prep.el.style.setProperty("transition", "none", "important");
                const batchActual = await shoot(union, describe(el));
                for (const item of savedGroup) item.entry.prep.el.style.setProperty("clip-path", item.entry.mask, "important");
                const batchMasked = await shoot(union, describe(el));
                for (const item of savedGroup) restore(item.entry.prep.el, "clip-path", item.clipPath);
                await nextFrame(2);
                const batchRestored = await shoot(union, describe(el));
                for (const entry of group) {
                  const ownPoint = (px: number, py: number) => entry.sourceRects.some((box) =>
                    px >= box.left - 0.5 && px < box.right + 0.5 && py >= box.top - 0.5 && py < box.bottom + 0.5,
                  );
                  const firstDiff = await differences(batchActual, batchMasked, batchMasked, null, null, [], undefined, null, [], union, entry.rect, entry.prep.initial.width, entry.prep.initial.height, entry.corners, entry.prep.initial.native, entry.prep.clipped, entry.prep.clippedContents, false, [], false, ownPoint, null, null, null, [], [], null, entry.clip);
                  const secondDiff = firstDiff || batchRestored === batchActual ? firstDiff :
                    await differences(batchRestored, batchMasked, batchMasked, null, null, [], undefined, null, [], union, entry.rect, entry.prep.initial.width, entry.prep.initial.height, entry.corners, entry.prep.initial.native, entry.prep.clipped, entry.prep.clippedContents, false, [], false, ownPoint, null, null, null, [], [], null, entry.clip);
                  if (!firstDiff && !secondDiff) done[entry.index] = 1;
                  else forceSingle[entry.index] = 1;
                }
              } finally {
                for (const item of savedGroup) {
                  restore(item.entry.prep.el, "clip-path", item.clipPath);
                  void getComputedStyle(item.entry.prep.el).opacity;
                  restore(item.entry.prep.el, "transition", item.transition);
                }
                for (const item of savedGroup) restoreStyle(item.entry.prep.el, item.originalStyle, item.normalizedStyle);
                decoded.clear();
              }
              if (done[position]) continue;
            }
          }
        }
      }
      const { initial, nested, style, ownEffects, ownBorderImage, scaleX, scaleY, siblings, outlines, surfaceLayers, clipped, clippedContents, strokes } = single;
      const layers = [el, ...siblings, ...outlines].map((layer) => ({
        el: layer,
        originalStyle: layer.getAttribute("style"),
        normalizedStyle: layer.style.cssText,
        saved: new Map(["clip-path", "opacity", "box-shadow", "outline", "transition"].map((property) => [property, save(layer, property)])),
      }));
      const covers = (other: HTMLElement, rect: DOMRect) => {
        const box = other.getBoundingClientRect();
        if (![box.left - rect.left, box.top - rect.top, box.right - rect.right, box.bottom - rect.bottom].every((distance) => Math.abs(distance) < 0.5)) return false;
        const otherStyle = getComputedStyle(other);
        const opaqueCover = Number(otherStyle.opacity) === 1 && otherStyle.clipPath === "none" && otherStyle.maskImage === "none" && otherStyle.filter === "none" && otherStyle.mixBlendMode === "normal" &&
          otherStyle.backgroundImage === "none" && otherStyle.backgroundClip === "border-box" &&
          names.every(({ property }) => parseFloat(otherStyle[`border${property}Radius`]) === 0) && opaque(otherStyle.backgroundColor);
        if (!opaqueCover) return false;
        const ownStyle = el.getAttribute("style")!;
        const siblingStyle = other.getAttribute("style")!;
        const x = (Math.max(0, rect.left) + Math.min(innerWidth, rect.right)) / 2;
        const y = (Math.max(0, rect.top) + Math.min(innerHeight, rect.bottom)) / 2;
        try {
          el.style.setProperty("pointer-events", "auto", "important");
          other.style.setProperty("pointer-events", "auto", "important");
          return other.contains(document.elementFromPoint(x, y));
        } finally {
          el.setAttribute("style", ownStyle);
          other.setAttribute("style", siblingStyle);
        }
      };
      let showNested: (() => void) | undefined;
      let found: { corner: number; x: number; y: number } | null = null;
      try {
        showNested = hideNested(nested);
        for (const layer of layers) layer.el.style.setProperty("transition", "none", "important");
        const blocks: ScrollLogicalPosition[] = el.getBoundingClientRect().height > innerHeight ? ["start", "end"] : ["nearest"];
        const inlines: ScrollLogicalPosition[] = el.getBoundingClientRect().width > innerWidth ? ["start", "end"] : ["nearest"];
        for (const block of blocks) {
          for (const inline of inlines) {
            const scrolledFrom = scrollState();
            el.scrollIntoView({ block, inline, behavior: "instant" });
            // A scroll that moved nothing paints nothing new, so the frames it would wait for are skipped.
            if (scrollState() !== scrolledFrom) {
              prepared.clear();
              await nextFrame(2);
            }
            const r = el.getBoundingClientRect();
            const clip = clipOf(r);
            if (clip.width < 1 || clip.height < 1) continue;
            const active = layers.filter((layer) => layer.el === el || !(layer.el instanceof HTMLElement) || !covers(layer.el, r));
            const sources = [...new Set(active.flatMap((layer) => [layer.el, ...layer.el.querySelectorAll("*")]))].filter(visible);
            const sourceRects = sources.map((source) => source.getBoundingClientRect());
            const composited = sources.some((source) => [null, "::before", "::after"].some((pseudo) => {
              const computed = getComputedStyle(source, pseudo);
              return (computed.backdropFilter && computed.backdropFilter !== "none") || (computed.filter && computed.filter !== "none");
            }));
            const sameCorners = async (first: string, second: string) => {
              const [a, b] = await together([pixels(first), pixels(second)] as const);
              if (a.width !== b.width || a.height !== b.height) throw new Error("squircle-paint screenshots changed size during measurement");
              const scaleX = a.width / clip.width;
              const scaleY = a.height / clip.height;
              for (const fragment of fragments) {
                for (const [index, corner] of fragment.corners.entries()) {
                  if (!corner.squircle) continue;
                  const left = index === 0 || index === 3;
                  const top = index < 2;
                  const centerX = left ? fragment.rect.left + corner.x * fragment.rect.width / fragment.width : fragment.rect.right - corner.x * fragment.rect.width / fragment.width;
                  const centerY = top ? fragment.rect.top + corner.y * fragment.rect.height / fragment.height : fragment.rect.bottom - corner.y * fragment.rect.height / fragment.height;
                  const guardX = Math.ceil(scaleX * 0.75) + 1;
                  const guardY = Math.ceil(scaleY * 0.75) + 1;
                  const x = (centerX - clip.x) * scaleX;
                  const y = (centerY - clip.y) * scaleY;
                  const startX = left ? 0 : Math.max(0, Math.floor(x) - guardX);
                  const endX = left ? Math.min(a.width, Math.ceil(x) + guardX) : a.width;
                  const startY = top ? 0 : Math.max(0, Math.floor(y) - guardY);
                  const endY = top ? Math.min(a.height, Math.ceil(y) + guardY) : a.height;
                  for (let py = startY; py < endY; py++) {
                    for (let px = startX; px < endX; px++) {
                      const offset = (py * a.width + px) * 4;
                      if (a.data[offset] !== b.data[offset] || a.data[offset + 1] !== b.data[offset + 1] ||
                        a.data[offset + 2] !== b.data[offset + 2] || a.data[offset + 3] !== b.data[offset + 3]) return false;
                    }
                  }
                }
              }
              return true;
            };
            const captureFrame = async () => {
              if (!composited) return shoot(clip, describe(el));
              let previous = await shoot(clip, describe(el));
              for (let frame = 0; frame < 4; frame++) {
                await nextFrame(2);
                const current = await shoot(clip, describe(el));
                if (current === previous || await sameCorners(previous, current)) return current;
                previous = current;
              }
              throw new Error(`squircle-paint could not capture a stable corner on ${describe(el)}`);
            };
          let effectBounds: { rect: DOMRect; pad: number }[] | undefined;
          let unboundedEffect = false;
          let hasPseudo = false;
          let blockedHit = false;
          let stopHit: (() => void) | undefined;
          const attributable = (px: number, py: number) => {
            if (sourceRects.some((rect) => {
              return px >= rect.left - 0.5 && px < rect.right + 0.5 && py >= rect.top - 0.5 && py < rect.bottom + 0.5;
            })) return true;
            const unbounded = (computed: CSSStyleDeclaration) => {
              const filter = computed.filter || "none";
              const colorOnly = /^(?:(?:brightness|contrast|grayscale|hue-rotate|invert|opacity|saturate|sepia)\([^()]*\)\s*)+$/i;
              return (filter !== "none" && !colorOnly.test(filter)) || (computed.textShadow || "none") !== "none" ||
                computed.borderImageOutset.split(/\s+/).some((value) => parseFloat(value) > 0);
            };
            if (!effectBounds) {
              effectBounds = [];
              for (const [index, source] of sources.entries()) {
                const computed = getComputedStyle(source);
                if (computed.display === "list-item" || unbounded(computed)) unboundedEffect = true;
                const shadowLengths = computed.boxShadow === "none" ? [] : computed.boxShadow.match(/-?(?:\d+|\d*\.\d+)px/g) ?? [];
                const outline = computed.outlineStyle === "none" ? 0 :
                  Math.abs(parseFloat(computed.outlineWidth) || 0) + Math.abs(parseFloat(computed.outlineOffset) || 0);
                const pad = 2 * (outline + shadowLengths.reduce((sum, value) => sum + Math.abs(parseFloat(value)), 0));
                if (pad > 0) {
                  const rect = sourceRects[index]!;
                  const size = source instanceof HTMLElement ? dimensions(source, computed) : null;
                  const scale = size && size.width && size.height
                    ? Math.max(1, rect.width / size.width, rect.height / size.height) : 1;
                  effectBounds.push({ rect, pad: pad * scale });
                }
                for (const pseudo of ["::before", "::after"]) {
                  const style = getComputedStyle(source, pseudo);
                  if (style.content === "none" || style.content === "normal") continue;
                  hasPseudo = true;
                  if (style.boxShadow !== "none" || style.outlineStyle !== "none" || unbounded(style)) unboundedEffect = true;
                }
              }
            }
            if (unboundedEffect || effectBounds.some(({ rect, pad }) =>
              px >= rect.left - pad && px < rect.right + pad && py >= rect.top - pad && py < rect.bottom + pad,
            )) return true;
            if (!hasPseudo) return false;
            if (!stopHit) {
              const attribute = "data-ouro-paint-hit";
              const marker = `h${nextRef()}`;
              const saved = active.map(({ el }) => ({ el, value: el.getAttribute(attribute) }));
              const selector = `[${attribute}="${marker}"]`;
              const sheet = new CSSStyleSheet();
              sheet.replaceSync(`${selector}, ${selector} *, ${selector}::before, ${selector}::after, ${selector} *::before, ${selector} *::after { pointer-events: auto !important; }`);
              stopHit = () => {
                document.adoptedStyleSheets = document.adoptedStyleSheets.filter((current) => current !== sheet);
                for (const { el, value } of saved) {
                  if (value === null) el.removeAttribute(attribute);
                  else el.setAttribute(attribute, value);
                }
              };
              for (const { el } of saved) el.setAttribute(attribute, marker);
              document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
              blockedHit = sources.some((source) => {
                if (getComputedStyle(source).pointerEvents === "none") return true;
                return ["::before", "::after"].some((pseudo) => {
                  const style = getComputedStyle(source, pseudo);
                  return style.content !== "none" && style.content !== "normal" && style.pointerEvents === "none";
                });
              });
            }
            return blockedHit || document.elementsFromPoint(px, py).some((node) => active.some((layer) => layer.el.contains(node)));
          };
          const effectLayers = sources.filter(hasInlineStyle).filter((source) => {
            const computed = getComputedStyle(source);
            return computed.boxShadow !== "none" || computed.outlineStyle !== "none";
          }).map((el) => ({
            el,
            originalStyle: el.getAttribute("style"),
            normalizedStyle: el.style.cssText,
            saved: new Map(["box-shadow", "outline", "transition"].map((property) => [property, save(el, property)])),
          }));
          const rectangles = style.display === "inline" ? [...el.getClientRects()].filter((rect) => rect.width >= 2 && rect.height >= 2) : [];
          const fragmented = rectangles.length > 1;
          const horizontal = style.writingMode.startsWith("horizontal");
          const reverse = style.direction === "rtl";
          const cloned = style.boxDecorationBreak === "clone" || style.getPropertyValue("-webkit-box-decoration-break") === "clone";
          const start = horizontal ? (reverse ? [1, 2] : [0, 3]) : (reverse ? [2, 3] : [0, 1]);
          const end = horizontal ? (reverse ? [0, 3] : [1, 2]) : (reverse ? [0, 1] : [2, 3]);
          const fragments = (fragmented ? rectangles : [r]).map((rect, index, all) => {
            const corners = initial.corners.map((corner, cornerIndex) => {
              const present = !fragmented || cloned ||
                (index === 0 && start.includes(cornerIndex)) || (index === all.length - 1 && end.includes(cornerIndex));
              return present ? { ...corner } : { ...corner, x: 0, y: 0, squircle: false };
            });
            const width = fragmented ? rect.width / scaleX : initial.width;
            const height = fragmented ? rect.height / scaleY : initial.height;
            const [tl, tr, br, bl] = [corners[0]!, corners[1]!, corners[2]!, corners[3]!];
            const factor = Math.min(1, width / Math.max(1, tl.x + tr.x), width / Math.max(1, bl.x + br.x), height / Math.max(1, tl.y + bl.y), height / Math.max(1, tr.y + br.y));
            for (const corner of corners) { corner.x *= factor; corner.y *= factor; }
            return { rect, width, height, corners };
          });
          for (let attempt = 0; attempt < 2; attempt++) {
            const captureSolo = async (keep: ("before" | "after")[] = []) => {
              // Compare with the surface alone to separate its own shadow or outline from another layer's paint.
              const attribute = "data-ouro-paint-solo";
              const previous = el.getAttribute(attribute);
              const marker = `p${nextRef()}`;
              const probe = new CSSStyleSheet();
              // The impossible ID conjunction raises specificity without excluding the surface.
              const owner = `[${attribute}="${marker}"]:not(#ouro-paint-a#ouro-paint-b#ouro-paint-c)`;
              const selector = [
                `${owner} *`,
                ...(["before", "after"] as const).filter((pseudo) => !keep.includes(pseudo)).map((pseudo) => `${owner}::${pseudo}`),
              ].join(", ");
              probe.replaceSync(`${selector} { opacity: 0 !important; transition: none !important; }`);
              const originalStyle = el.getAttribute("style");
              const normalizedStyle = el.style.cssText;
              const radii = names.map(({ shape }) => ({ property: `border-${shape}-radius`, saved: save(el, `border-${shape}-radius`) }));
              const overrides = [...el.querySelectorAll("[style]")].flatMap((node) => {
                if (!hasInlineStyle(node)) return [];
                const opacity = node.style.getPropertyPriority("opacity") === "important";
                const transition = node.style.getPropertyPriority("transition-property") === "important";
                if (!opacity && !transition) return [];
                return [{
                  node, opacity, style: node.getAttribute("style")!, normalized: node.style.cssText,
                  savedOpacity: save(node, "opacity"), savedTransition: save(node, "transition-property"),
                  temporary: "",
                }];
              });
              try {
                for (const override of overrides) {
                  override.node.style.setProperty("transition-property", "none", "important");
                  if (override.opacity) override.node.style.setProperty("opacity", "0", "important");
                  override.temporary = override.node.getAttribute("style")!;
                }
                el.setAttribute(attribute, marker);
                document.adoptedStyleSheets = [...document.adoptedStyleSheets, probe];
                if (!initial.native) {
                  const computed = getComputedStyle(el);
                  const length = radiusLength;
                  for (const [index, corner] of initial.corners.entries()) {
                    if (!corner.squircle || corner.native) continue;
                    const raw = computed.getPropertyValue(`--sq-${names[index]!.key}`).trim();
                    const [currentX, currentY = currentX] = radiusParts(computed.getPropertyValue(radii[index]!.property).trim());
                    const x = length(raw, initial.width) * 0.55;
                    const y = length(raw, initial.height) * 0.55;
                    if (Math.abs(length(currentX!, initial.width) - x) > 0.5 || Math.abs(length(currentY!, initial.height) - y) > 0.5) {
                      el.style.setProperty(radii[index]!.property, `${x}px ${y}px`, "important");
                    }
                  }
                }
                for (const layer of active.slice(1)) layer.el.style.setProperty("opacity", "0", "important");
                // A descendant without a box paints nothing, and some never take the probe's style: Chromium keeps a
                // video's <source> and <track> out of its rendered tree, so their opacity stays 1 (ouro-ui#5565).
                const painting = () => [...el.querySelectorAll("*")].find((node) => getComputedStyle(node).opacity !== "0" && node.getClientRects().length > 0);
                const isolated = () => !painting() &&
                  (["before", "after"] as const).filter((pseudo) => !keep.includes(pseudo)).every((pseudo) => {
                    const computed = getComputedStyle(el, `::${pseudo}`);
                    return computed.content === "none" || computed.content === "normal" || computed.opacity === "0";
                  });
                const unisolated = () => {
                  const node = painting();
                  return new Error(`squircle-paint could not isolate a surface's descendant paint: ${node ? `${describe(node)} in ${describe(el)}` : `${describe(el)}::before or ::after`}`);
                };
                // Wait on the condition, not a fixed frame count: a loaded runner takes longer to apply the probe.
                for (let frames = 0; frames < 90 && (frames < 2 || !isolated()); frames++) {
                  await nextFrame(1);
                }
                if (!isolated()) throw unisolated();
                const frame = await captureFrame();
                if (!isolated()) throw unisolated();
                return frame;
              } finally {
                // Restore opacity before transitions, or a pseudo-element can animate from the probe's zero.
                probe.replaceSync(`${selector} { transition: none !important; }`);
                for (const override of overrides) {
                  if (override.opacity && override.node.style.getPropertyValue("opacity") === "0" &&
                    override.node.style.getPropertyPriority("opacity") === "important") {
                    restore(override.node, "opacity", override.savedOpacity);
                  }
                }
                for (const node of [el, ...el.querySelectorAll("*")]) {
                  void getComputedStyle(node).opacity;
                  void getComputedStyle(node, "::before").opacity;
                  void getComputedStyle(node, "::after").opacity;
                }
                document.adoptedStyleSheets = document.adoptedStyleSheets.filter((sheet) => sheet !== probe);
                if (previous === null) el.removeAttribute(attribute);
                else el.setAttribute(attribute, previous);
                for (const { property, saved } of radii) restore(el, property, saved);
                restoreStyle(el, originalStyle, normalizedStyle);
                for (const override of overrides) {
                  if (override.node.getAttribute("style") === override.temporary || override.node.getAttribute("style") === override.style) {
                    override.node.setAttribute("style", override.style);
                  } else {
                    if (override.opacity) restore(override.node, "opacity", override.savedOpacity);
                    restore(override.node, "transition-property", override.savedTransition);
                    if (override.node.style.cssText === override.normalized) override.node.setAttribute("style", override.style);
                  }
                }
                for (const layer of active.slice(1)) restore(layer.el, "opacity", layer.saved.get("opacity")!);
              }
            };
            const actual = await captureFrame();
            // A mask can change how a browser composites the restored shadow, so take this reference first.
            let solo = ownEffects ? await captureSolo() : null;
            let masked: string | null = null;
            let hidden: string | null = null;
            const captureMasked = async () => {
              for (const layer of active) {
                const layerRect = layer.el.getBoundingClientRect();
                const layerStyle = getComputedStyle(layer.el);
                const { width: layerWidth, height: layerHeight } = layer.el instanceof HTMLElement
                  ? dimensions(layer.el, layerStyle) : { width: parseFloat(layerStyle.width), height: parseFloat(layerStyle.height) };
                const layerScaleX = layerRect.width / layerWidth;
                const layerScaleY = layerRect.height / layerHeight;
                const regions = fragments.map((fragment) => {
                  const x = scaleX / layerScaleX;
                  const y = scaleY / layerScaleY;
                  return {
                    width: fragment.width * x, height: fragment.height * y,
                    corners: fragment.corners.map((corner) => ({ ...corner, x: corner.x * x, y: corner.y * y })),
                    offsetX: (fragment.rect.left - layerRect.left) / layerScaleX,
                    offsetY: (fragment.rect.top - layerRect.top) / layerScaleY,
                  };
                });
                layer.el.style.setProperty("clip-path", clipPath(regions), "important");
              }
              masked = await captureFrame();
            };
            const captureHidden = async () => {
              for (const layer of active) layer.el.style.setProperty("opacity", "0", "important");
              hidden = await captureFrame();
            };
            const restoreLayers = () => {
              for (const layer of active) {
                restore(layer.el, "opacity", layer.saved.get("opacity")!);
                restore(layer.el, "clip-path", layer.saved.get("clip-path")!);
              }
            };
            let clippedEffects: boolean[] = [];
            let withoutLines: string | null = null;
            let clippedBadgeBackground: ((x: number, y: number) => boolean) | undefined;
            const compare = async (withoutBadges: string | null, badges: DOMRect[], withoutStrokes: string | null, restored: string | null = null, withoutEffects: string | null = null, roundedEffects: boolean[] = [], withoutNativePaint: string | null = null, current = actual) => {
              try {
                for (const fragment of fragments) {
                  const otherFragments = fragments.filter((other) => other !== fragment).map((other) => other.rect);
                  const result = await differences(current, masked ?? solo!, hidden ?? masked ?? solo!, solo, withoutBadges, badges, clippedBadgeBackground, withoutStrokes, strokes, clip, fragment.rect, fragment.width, fragment.height, fragment.corners, initial.native, clipped, clippedContents, ownBorderImage, otherFragments, fragmented, attributable, restored, withoutEffects, withoutNativePaint, roundedEffects, clippedEffects, withoutLines);
                  if (result) return { ...result, x: Math.round(result.x + fragment.rect.left - r.left), y: Math.round(result.y + fragment.rect.top - r.top) };
                }
                return null;
              } finally {
                stopHit?.();
                stopHit = undefined;
              }
            };
            // On a clean surface, `differences` skips every pixel whose delta against `solo` (native shadowed) or
            // `masked` (unfragmented plain) is < 2, so `hidden` (and `masked` for native `solo`) is only needed when a
            // corner pixel actually differs. A retry (`attempt === 1`) always takes every capture eagerly.
            let differs: { corner: number; x: number; y: number } | null;
            if (attempt === 0 && solo && initial.native && !ownBorderImage) {
              differs = await compare(null, [], null);
              if (differs) {
                await captureMasked();
                await captureHidden();
                restoreLayers();
                differs = await compare(null, [], null);
              }
            } else {
              await captureMasked();
              if (attempt === 0 && !solo && !fragmented) {
                restoreLayers();
                differs = await compare(null, [], null);
                if (differs) {
                  await captureHidden();
                  restoreLayers();
                  differs = await compare(null, [], null);
                }
              } else {
                await captureHidden();
                restoreLayers();
                differs = await compare(null, [], null);
              }
            }
            if (differs && !solo) {
              solo = await captureSolo();
              differs = await compare(null, [], null);
            }
            if (differs && initial.native && style.position !== "static") {
              const shadows = (["before", "after"] as const).filter((pseudo) => {
                const layer = getComputedStyle(el, `::${pseudo}`);
                const zero = (value: string) => parseFloat(value) === 0;
                const unchanged = (property: string) => ["", "none"].includes(layer.getPropertyValue(property));
                const sameCorners = names.every(({ property, shape }) => [
                  layer[`border${property}Radius`] === style[`border${property}Radius`],
                  layer.getPropertyValue(`corner-${shape}-shape`) === style.getPropertyValue(`corner-${shape}-shape`),
                ].every(Boolean));
                return [
                  layer.content === '""', layer.position === "absolute", layer.boxShadow !== "none",
                  layer.borderImageSource === "none", layer.outlineStyle === "none", layer.mixBlendMode === "normal",
                  ["transform", "translate", "rotate", "scale", "filter", "backdrop-filter", "clip-path", "mask-image"].every(unchanged),
                  [style.borderLeftWidth, style.borderTopWidth, style.borderRightWidth, style.borderBottomWidth,
                    layer.left, layer.top, layer.marginLeft, layer.marginTop, layer.marginRight, layer.marginBottom,
                    layer.paddingLeft, layer.paddingTop, layer.paddingRight, layer.paddingBottom,
                    layer.borderLeftWidth, layer.borderTopWidth, layer.borderRightWidth, layer.borderBottomWidth].every(zero),
                  [parseFloat(layer.width) - initial.width, parseFloat(layer.height) - initial.height].every((value) => Math.abs(value) <= 0.01),
                  sameCorners,
                ].every(Boolean);
              });
              if (shadows.length) {
                solo = await captureSolo(shadows);
                differs = await compare(null, [], null);
              }
            }
            if (differs) {
              const dividers = sources.flatMap((source) => ["before", "after"].flatMap((pseudo) =>
                detachedDivider(source, getComputedStyle(source, `::${pseudo}`), r) ? [{ source, pseudo }] : [],
              ));
              const ancestors: Element[] = [];
              for (let parent = el.parentElement; parent; parent = parent.parentElement) ancestors.push(parent);
              const underlines = fragmented ? [...new Set([...sources, ...ancestors])].filter((source) => {
                const style = getComputedStyle(source);
                const thickness = style.textDecorationThickness;
                return style.textDecorationLine.split(/\s+/).includes("underline") &&
                  /^\d+(?:\.\d+)?px$/.test(thickness) && parseFloat(thickness) > 0 && parseFloat(thickness) <= 2;
              }) : [];
              if (dividers.length || underlines.length) {
                const attribute = "data-ouro-paint-line";
                const marker = `l${nextRef()}`;
                const saved = new Map([...dividers.map(({ source }) => source), ...underlines].map((source) => [source, source.getAttribute(attribute)]));
                const mark = (source: Element, suffix: string) => {
                  const token = `${marker}-${suffix}`;
                  source.setAttribute(attribute, `${source.getAttribute(attribute) ?? ""} ${token}`.trim());
                  return `[${attribute}~="${token}"]`;
                };
                const dividerSelectors = dividers.map(({ source, pseudo }) => `${mark(source, pseudo)}::${pseudo}`);
                const underlineSelectors = underlines.map((source) => mark(source, "underline"));
                const sheet = new CSSStyleSheet();
                sheet.replaceSync([
                  dividerSelectors.length ? `${dividerSelectors.join(", ")} { visibility: hidden !important; }` : "",
                  underlineSelectors.length ? `${underlineSelectors.join(", ")} { text-decoration-color: transparent !important; }` : "",
                ].join("\n"));
                const overrides = underlines.flatMap((source) =>
                  hasInlineStyle(source) && source.style.getPropertyPriority("text-decoration-color") === "important"
                    ? [{
                        source, style: source.getAttribute("style")!, normalized: source.style.cssText,
                        color: save(source, "text-decoration-color"),
                        written: save(source, "text-decoration-color"), temporary: "",
                      }]
                    : [],
                );
                try {
                  for (const override of overrides) {
                    override.source.style.setProperty("text-decoration-color", "transparent", "important");
                    override.temporary = override.source.getAttribute("style")!;
                    override.written = save(override.source, "text-decoration-color");
                  }
                  document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
                  withoutLines = await captureFrame();
                } finally {
                  document.adoptedStyleSheets = document.adoptedStyleSheets.filter((current) => current !== sheet);
                  for (const override of overrides) {
                    if (override.source.getAttribute("style") === override.temporary) {
                      override.source.setAttribute("style", override.style);
                    } else {
                      const current = save(override.source, "text-decoration-color");
                      if (current.value === override.written.value && current.priority === override.written.priority) {
                        restore(override.source, "text-decoration-color", override.color);
                      }
                      restoreStyle(override.source, override.style, override.normalized);
                    }
                  }
                  for (const [source, value] of saved) {
                    if (value === null) source.removeAttribute(attribute);
                    else source.setAttribute(attribute, value);
                  }
                }
                differs = await compare(null, [], null);
              }
            }
            let withoutEffects: string | null = null;
            let roundedEffects: boolean[] = [];
            if (differs && effectLayers.length) {
              const computed = getComputedStyle(el);
              const length = radiusLength;
              const roundedLayers = effectLayers.filter((layer) => initial.corners.every((corner, index) => {
                if (!corner.squircle) return true;
                if (layer.el === el) {
                  if (corner.native) return true;
                  const raw = computed.getPropertyValue(`--sq-${names[index]!.key}`).trim();
                  const [x, y = x] = radiusParts(computed[`border${names[index]!.property}Radius`]);
                  return Math.abs(length(x!, initial.width) - length(raw, initial.width) * 0.55) < 0.5 &&
                    Math.abs(length(y!, initial.height) - length(raw, initial.height) * 0.55) < 0.5;
                }
                const rect = layer.el.getBoundingClientRect();
                if (![rect.left - r.left, rect.top - r.top, rect.right - r.right, rect.bottom - r.bottom].every((distance) => Math.abs(distance) < 0.5)) return false;
                const layerStyle = getComputedStyle(layer.el);
                const { width, height } = layer.el instanceof HTMLElement
                  ? dimensions(layer.el, layerStyle) : { width: parseFloat(layerStyle.width), height: parseFloat(layerStyle.height) };
                if (!(width > 0 && height > 0)) return false;
                const [x, y = x] = radiusParts(layerStyle[`border${names[index]!.property}Radius`]);
                return length(x!, width) * rect.width / width + 0.5 >= corner.x * scaleX * 0.55 &&
                  length(y!, height) * rect.height / height + 0.5 >= corner.y * scaleY * 0.55;
              }));
              roundedEffects = initial.corners.map((corner) => corner.squircle && roundedLayers.length > 0);
              const original = el.getAttribute("style");
              const normalized = el.style.cssText;
              const pointer = save(el, "pointer-events");
              try {
                el.style.setProperty("pointer-events", "auto", "important");
                // This point lies inside the fallback circle but outside the squircle.
                const fraction = 0.015;
                const circle = 0.55 - Math.sqrt(0.55 ** 2 - (0.55 - fraction) ** 2);
                const squircle = 1 - (1 - (1 - fraction) ** 4) ** 0.25;
                clippedEffects = initial.corners.map((corner, index) => {
                  if (!ownEffects || corner.native) return true;
                  const dx = fraction * corner.x * scaleX;
                  const dy = (circle + squircle) / 2 * corner.y * scaleY;
                  const x = index === 0 || index === 3 ? r.left + dx : r.right - dx;
                  const y = index < 2 ? r.top + dy : r.bottom - dy;
                  return x >= 0 && y >= 0 && x < innerWidth && y < innerHeight && !document.elementsFromPoint(x, y).includes(el);
                });
              } finally {
                restore(el, "pointer-events", pointer);
                restoreStyle(el, original, normalized);
              }
              // Keep unrelated child effects visible so their leaking paint is still checked.
              if (roundedLayers.length) {
                try {
                  // Repaint the restored surface before removing effects; Chromium can otherwise capture the previous mask.
                  await captureFrame();
                  for (const layer of roundedLayers) {
                    layer.el.style.setProperty("transition", "none", "important");
                    layer.el.style.setProperty("box-shadow", "none", "important");
                    layer.el.style.setProperty("outline", "none", "important");
                  }
                  await nextFrame(2);
                  withoutEffects = await captureFrame();
                } finally {
                  for (const layer of roundedLayers) {
                    restore(layer.el, "box-shadow", layer.saved.get("box-shadow")!);
                    restore(layer.el, "outline", layer.saved.get("outline")!);
                    restore(layer.el, "transition", layer.saved.get("transition")!);
                    restoreStyle(layer.el, layer.originalStyle, layer.normalizedStyle);
                  }
                }
                differs = await compare(null, [], null, null, withoutEffects, roundedEffects);
              }
            }
            let withoutNativePaint: string | null = null;
            if (differs && withoutEffects && initial.native) {
              const matching = sources.filter((source): source is HTMLElement => {
                if (!(source instanceof HTMLElement) || source === el) return false;
                const rect = source.getBoundingClientRect();
                if (![rect.left - r.left, rect.top - r.top, rect.right - r.right, rect.bottom - r.bottom].every((distance) => Math.abs(distance) < 0.01)) return false;
                const shape = geometry(source);
                if (!shape?.native) return false;
                return shape.corners.every((corner, index) => {
                  const expected = initial.corners[index]!;
                  return corner.squircle === expected.squircle &&
                    Math.abs(corner.x * rect.width / shape.width - expected.x * scaleX) < 0.01 &&
                    Math.abs(corner.y * rect.height / shape.height - expected.y * scaleY) < 0.01;
                });
              });
              if (matching.length > 0) {
                // Remove only matching native fills and borders; square descendants and effects stay in the comparison.
                const properties = ["background-color", "background-image", "border-top-color", "border-right-color", "border-bottom-color", "border-left-color", "transition"];
                const observed = [...new Set(matching.flatMap((source) => [source, ...source.querySelectorAll("*")]))].flatMap((node) =>
                  [null, "::before", "::after"].map((pseudo) => ({ node, pseudo, own: pseudo === null && matching.some((source) => source === node) })),
                );
                const snapshot = ({ node, pseudo, own }: (typeof observed)[number]) => {
                  const style = getComputedStyle(node, pseudo);
                  return Array.from({ length: style.length }, (_, index) => style.item(index))
                    .filter((property) => !own || !(
                      property.startsWith("background") || property.startsWith("transition") ||
                      (property.startsWith("border") && (property.endsWith("color") ||
                        /^border(?:-(?:top|right|bottom|left|block(?:-(?:start|end))?|inline(?:-(?:start|end))?))?$/.test(property)))
                    ))
                    .map((property) => `${property}:${style.getPropertyValue(property)}`).join("\0");
                };
                const before = observed.map(snapshot);
                const saved = matching.map((source) => ({
                  source, style: source.getAttribute("style"), normalized: source.style.cssText,
                  values: new Map(properties.map((property) => [property, save(source, property)])),
                }));
                const replacement = (property: string) => property === "background-image" || property === "transition" ? "none" : "transparent";
                try {
                  for (const { source } of saved) {
                    for (const property of properties) source.style.setProperty(property, replacement(property), "important");
                  }
                  await nextFrame(2);
                  // `inherit` can make hiding a fill also hide a descendant or pseudo-element's square paint.
                  if (observed.every((entry, index) => snapshot(entry) === before[index])) {
                    const isolated = await captureFrame();
                    if (observed.every((entry, index) => snapshot(entry) === before[index])) withoutNativePaint = isolated;
                  }
                } finally {
                  for (const { source, style, normalized, values } of saved) {
                    for (const property of properties) {
                      if (source.style.getPropertyValue(property) === replacement(property) && source.style.getPropertyPriority(property) === "important") {
                        restore(source, property, values.get(property)!);
                      }
                    }
                    restoreStyle(source, style, normalized);
                  }
                }
                differs = await compare(null, [], null, null, withoutEffects, roundedEffects, withoutNativePaint);
              }
            }
            let withoutStrokes: string | null = null;
            if (differs && strokes.length) {
              const saved = strokes.map(({ node }) => ({
                node,
                style: node.getAttribute("style"),
                normalized: node.style.cssText,
                opacity: save(node, "opacity"),
                transition: save(node, "transition"),
              }));
              try {
                for (const { node } of saved) {
                  node.style.setProperty("transition", "none", "important");
                  node.style.setProperty("opacity", "0", "important");
                }
                withoutStrokes = await captureFrame();
              } finally {
                for (const { node, style, normalized, opacity, transition } of saved) {
                  restore(node, "opacity", opacity);
                  restore(node, "transition", transition);
                  restoreStyle(node, style, normalized);
                }
              }
              differs = await compare(null, [], withoutStrokes, null, withoutEffects, roundedEffects, withoutNativePaint);
            }
            let withoutBadges: string | null = null;
            let badgeRects: DOMRect[] = [];
            if (differs) {
              const detached = surfaceLayers.filter((other): other is HTMLElement => {
                if (!(other instanceof HTMLElement) || !hasPaint(other)) return false;
                const rect = other.getBoundingClientRect();
                if (!(rect.right <= r.left || rect.left >= r.right || rect.bottom <= r.top || rect.top >= r.bottom)) return false;
                const radius = Math.min(rect.width, rect.height) / 2;
                if (radius < 1) return false;
                const style = getComputedStyle(other);
                const length = radiusLength;
                return names.every(({ property }) => {
                  const [x, y = x] = radiusParts(style[`border${property}Radius`]);
                  return length(x!, other.offsetWidth) >= radius && length(y!, other.offsetHeight) >= radius;
                });
              });
              const badges = [...new Set([...notchedBadges(el, siblings, r, initial, outlines.length > 0), ...detached])];
              if (badges.length) {
                const saved = badges.map((badge) => ({
                  badge,
                  style: badge.getAttribute("style"),
                  normalized: badge.style.cssText,
                  opacity: save(badge, "opacity"),
                  transition: save(badge, "transition"),
                }));
                try {
                  for (const { badge } of saved) {
                    badge.style.setProperty("transition", "none", "important");
                    badge.style.setProperty("opacity", "0", "important");
                  }
                  withoutBadges = await captureFrame();
                } finally {
                  for (const { badge, style, normalized, opacity, transition } of saved) {
                    restore(badge, "opacity", opacity);
                    restore(badge, "transition", transition);
                    restoreStyle(badge, style, normalized);
                  }
                }
                badgeRects = badges.map((badge) => badge.getBoundingClientRect());
                const unbadged = sources.filter((source) => !badges.some((badge) => badge.contains(source)));
                const painted = unbadged.filter((source) => {
                  const style = getComputedStyle(source);
                  return hasPaint(source) || style.filter !== "none" || style.textShadow !== "none" ||
                    [...source.childNodes].some((node) => node.nodeType === Node.TEXT_NODE && node.textContent?.trim()) ||
                    ["::before", "::after"].some((pseudo) => {
                      const content = getComputedStyle(source, pseudo).content;
                      return content !== "none" && content !== "normal" && content !== '""';
                    });
                });
                const clips = painted.map((source) => {
                  const candidates: InlineElement[] = [];
                  for (let ancestor: Element | null = source; ancestor; ancestor = ancestor.parentElement) {
                    if (hasInlineStyle(ancestor) && getComputedStyle(ancestor).clipPath !== "none") candidates.push(ancestor);
                    if (active.some((layer) => layer.el === ancestor)) break;
                  }
                  return candidates;
                });
                // If every remaining painted source is clipped away at this point, its residual is clip antialiasing.
                clippedBadgeBackground = (x, y) => painted.length > 0 && clips.every((candidates) => candidates.some((candidate) => {
                  const original = candidate.getAttribute("style");
                  const normalized = candidate.style.cssText;
                  const pointer = save(candidate, "pointer-events");
                  try {
                    candidate.style.setProperty("pointer-events", "auto", "important");
                    return !document.elementsFromPoint(x, y).includes(candidate);
                  } finally {
                    restore(candidate, "pointer-events", pointer);
                    restoreStyle(candidate, original, normalized);
                  }
                }));
                differs = await compare(withoutBadges, badgeRects, withoutStrokes, null, withoutEffects, roundedEffects, withoutNativePaint);
              }
            }
            let changed = false;
            // Restored layers can still show the masked frame until the compositor catches up.
            await nextFrame(2);
            if (differs) {
              const restored = await captureFrame();
              differs = await compare(withoutBadges, badgeRects, withoutStrokes, restored, withoutEffects, roundedEffects, withoutNativePaint);
              changed = !differs;
            } else {
              const restored = await captureFrame();
              if (restored !== actual) {
                let restoredDifference = await compare(withoutBadges, badgeRects, withoutStrokes, null, withoutEffects, roundedEffects, withoutNativePaint, restored);
                if (restoredDifference && !hidden) {
                  if (!masked) await captureMasked();
                  await captureHidden();
                  restoreLayers();
                  await nextFrame(2);
                  restoredDifference = await compare(withoutBadges, badgeRects, withoutStrokes, null, withoutEffects, roundedEffects, withoutNativePaint, restored);
                }
                if (restoredDifference && !solo) {
                  solo = await captureSolo();
                  differs = await compare(withoutBadges, badgeRects, withoutStrokes, restored, withoutEffects, roundedEffects, withoutNativePaint);
                  restoredDifference = await compare(withoutBadges, badgeRects, withoutStrokes, null, withoutEffects, roundedEffects, withoutNativePaint, restored);
                }
                changed = !differs && restoredDifference !== null;
              }
            }
            if (differs) { found = differs; break; }
            if (!changed) break;
            if (attempt === 1) throw new Error(`squircle-paint could not capture a stable corner on ${describe(el)}`);
          }
          if (found) break;
        }
        if (found) break;
      }
    } finally {
      for (const layer of layers) {
        for (const [property, value] of layer.saved) if (property !== "transition") restore(layer.el, property, value);
        void getComputedStyle(layer.el).opacity;
        restore(layer.el, "transition", layer.saved.get("transition")!);
      }
      for (const layer of layers) restoreStyle(layer.el, layer.originalStyle, layer.normalizedStyle);
      showNested?.();
      decoded.clear();
    }
      done[position] = 1;
      if (found) {
        const corner = ["top left", "top right", "bottom right", "bottom left"][found.corner]!;
        issues.push({ ref: ref(el), rule: "squircle-paint", element: describe(el), detail: `paint shows outside the ${corner} squircle corner at (${found.x}, ${found.y})` });
      }
    }
    threw = false;
  } finally {
    let scrollMoved = scrollX !== initialWindowScroll.x || scrollY !== initialWindowScroll.y;
    for (const [node, pos] of savedScrollers) {
      if (node.scrollLeft !== pos.left || node.scrollTop !== pos.top) {
        scrollMoved = true;
        node.scrollTo({ left: pos.left, top: pos.top, behavior: "instant" });
      }
    }
    if (scrollMoved) {
      window.scrollTo({ left: initialWindowScroll.x, top: initialWindowScroll.y, behavior: "instant" });
      if (!threw) await nextFrame(2);
    }
    decoded.clear();
  }
  return issues;
}
