export { findDesignIssues, listCornerMedia, mediaDrawn, readCorners, shownCorners };
export type { CornerMedia, CornerReading, DesignOptions };

import type { PageIssue } from "./size-check.ts";

// Runs in the page (page.evaluate), so nothing in it may close over anything outside its function. Design rules that
// measurement decides, after Refactoring UI (Wathan and Schoger) and the craft findings they came from:
//
//   giant-picture      a banner-shaped picture (scenery, 1.8 times as wide as tall or wider), in the flow, leads a
//                      content item (a card or entry with its own heading, not a figure, whose picture is its subject)
//                      and outweighs the words it introduces: it fills the item's width, is over `pictureShare` of the
//                      item's height, and over `pictureRatio` times the height of everything else in it
//   cramped-heading    a heading sits closer to a picture or a filled or framed box above it than half its own font
//                      size (a quarter, for its own item's picture, as a card's title under the card's picture): no room
//                      to breathe between a title and the art before it. What follows a heading belongs to it, so the
//                      space below isn't judged
//   nested-frame       a frame drawn inside a frame: a framed box hugging another within a few pixels on every side, or
//                      a lighter framed surface inside it, or a rounded, filled or framed box whose child has an edge
//                      of its own (a fill,
//                      a frame, or a picture that runs to its corner, not an icon or a clear logo), sits in its corner
//                      (under half the radius in) with a radius that isn't the outer radius less the inset, so the
//                      corners don't nest
//   doubled-line       two dividing lines side by side where one would separate: a divider (a border on some sides of
//                      a box, an hr, a separator or a hairline fill) within a few pixels of another line, or of a
//                      frame's edge, along most of its length, such as a list's last row's border over its card's
//   cut-off-edge       scrollable content cut off before the window edge into the same surface, without a visible edge
//   pane-edge          large adjoining panes split by a line, with no surface step, or with a notch in that step
//   count-badge        a count on a small filled pill laid over an icon: clipped by a box around it, its numerals'
//                      ink off the pill's middle by more than `badgeSlackPx`, or at another offset from its icon than
//                      the page's other count badges on icons of that size
//   off-centre-text    one line of words in a control (a button, a tab, a field's value or placeholder) whose cap
//                      height sits more than `textSlackPx` off the control's middle, as a placeholder pushed low by
//                      uneven padding does; a writing area tall enough for two lines starts at its top, and is left alone
//   off-centre-ink     a control holding a thing other than words (an icon, a picture, or a typed glyph such as "…")
//                      whose ink sits more than `inkSlackPx` off the control's middle, across or down: an icon read by
//                      what its drawing covers, a glyph by where its strokes fall, so a typed "…" on its baseline is low
//   baked-corner       (readCorners) a picture or video whose own pixels draw a corner of another colour, such as a
//                      screen recording of a window with its dark corner, inside the page's frame
//   type-scale         more text sizes, or more font weights in running text or in headings, than a type scale holds
//   giant-text         the size most of the page's running text is drawn at (by characters, outside headings) is over
//                      `readingPx`, as when an app grows its root type with the screen: on a 4K display at 1x the words
//                      read larger than they would at arm's length on a laptop. Emoji are pictures, not words: an
//                      emoji picker's grid, drawn large on purpose, is no running text
//   shadow-scale       more distinct shadows than an elevation scale holds
//   grey-on-colour     grey text on a coloured background, which reads washed out: use a shade of the background's hue
//   heading-hierarchy  a heading drawn larger than the heading it sits under, each at the largest size its text is drawn
//                      at (a title's span may set it)
//
//   squircle-missing  in an engine without corner-shape (WebKit's WKWebView), a drawn surface (a fill, a frame or a
//                      picture) rounded under half its size by a plain circular radius, not clipped to a squircle
//                      (the squircleCorners() build step does that). Circles and capsules,
//                      whose ends are round by design, and corners under `squirclePx` are no finding
//
// An element opts out of a rule with data-ouro-allow="<rule ids>" and a reason in data-ouro-allow-why, as the other rules
// do. `element` names the element the same way at every size; `detail` has this size's numbers.

interface DesignOptions {
  /** A content item's picture is giant over this share of the item's height… */
  pictureShare?: number;
  /** …and this many times the height of the rest of the item… */
  pictureRatio?: number;
  /** …and at least this tall, in CSS pixels. */
  pictureMin?: number;
  /** A heading needs this share of its font size clear above and below it. */
  headingRoom?: number;
  /** The gap, in pixels, under which a frame inside a frame reads as a double border. */
  hugPx?: number;
  /** The gap, in pixels, under which parallel lines read as one line drawn twice. */
  lineGapPx?: number;
  /** How far, in pixels, a count badge's numerals may sit from its middle. */
  badgeSlackPx?: number;
  /**
   * How far, in pixels, one line of a button's, tab's or badge's words may sit from its middle, by its cap height. The
   * default passes a font whose line box sits a little off its cap height, as shadcn's nova preset does, so the rule
   * names a layout that pushes words off, such as a bottom-aligned row.
   */
  textSlackPx?: number;
  /**
   * The same for a field's value or placeholder, which the browser centres by its line box, so the default passes a font
   * whose line box sits a little off its cap height, as shadcn's nova preset does.
   */
  fieldSlackPx?: number;
  /** How far, in pixels, the ink of a control's icon, picture or glyph may sit from the control's middle, across or down. */
  inkSlackPx?: number;
  /** The limit on a page's text sizes and font weights. */
  maxSizes?: number;
  maxWeights?: number;
  /** The limit on a page's distinct shadows. */
  maxShadows?: number;
  /** The cap, in CSS pixels, on the page's reading size: the size that carries its running text. */
  readingPx?: number;
  /** Whether the engine draws corner-shape; left out, the engine is asked. Only an engine without it is judged for squircle-missing. */
  cornerShape?: boolean;
  /** The radius, in CSS pixels, under which a circle's arc and a squircle's look alike. */
  squirclePx?: number;
  /** Keep the original nested-frame corner finding; the runner uses corners-nest instead. */
  legacyCorners?: boolean;
}

interface CornerMedia {
  ref: string;
  element: string;
  box: { x: number; y: number; width: number; height: number };
  radius: number;
  /** The colour behind the media's frame, which shows outside its rounded corners. */
  behind: number[];
  /** The colours the frame and the media draw at their edges themselves: borders and outlines, which a corner may show. */
  own: number[][];
}

interface CornerReading {
  ref: string;
  element: string;
  /** The picture of the media as drawn, a data: URL of a PNG at CSS pixels. */
  shot: string;
  radius: number;
  behind: number[];
  own: number[][];
  /** The corners the screen shows: on the screen, and not under another element (a fixed bar, say). */
  corners: string[];
}

function findDesignIssues({ pictureShare = 0.55, pictureRatio = 1.25, pictureMin = 240, headingRoom = 0.5, hugPx = 6, maxSizes = 10, maxWeights = 3, maxShadows = 5, readingPx = 24, cornerShape = CSS.supports("corner-shape", "squircle"), squirclePx = 4, lineGapPx = 6, badgeSlackPx = 0.75, textSlackPx = 2.5, fieldSlackPx = 1.5, legacyCorners = true, inkSlackPx = 1 }: DesignOptions = {}): PageIssue[] {
  const issues: PageIssue[] = [];
  const counter = window as unknown as { __ouroCheckRef?: number };
  const ref = (el: Element) => {
    counter.__ouroCheckRef = (counter.__ouroCheckRef ?? 0) + 1;
    const id = `d${counter.__ouroCheckRef}`;
    el.setAttribute("data-ouro-check-ref", `${el.getAttribute("data-ouro-check-ref") ?? ""} ${id}`.trim());
    return id;
  };
  const optedOut = (el: Element, rule: string) => {
    for (let n: Element | null = el; n; n = n.parentElement) {
      const rules = (n.getAttribute("data-ouro-allow") ?? "").split(/\s+/);
      if ((rules.includes(rule) || rules.includes("all")) && (n.getAttribute("data-ouro-allow-why") ?? "").trim()) return true;
    }
    return false;
  };
  const describe = (el: Element) => `${el.tagName.toLowerCase()}${el.id ? `#${el.id}` : ""}${el.classList.length ? `.${[...el.classList].slice(0, 3).join(".")}` : ""}`;
  const words = (el: Element) => (el.getAttribute("aria-label") || el.getAttribute("alt") || el.textContent || "").trim().replace(/\s+/g, " ");
  const quoted = (el: Element) => {
    const w = words(el);
    return w ? ` "${w.slice(0, 40)}${w.length > 40 ? "…" : ""}"` : "";
  };
  // The part of a box that is drawn: its rect cut by each ancestor that clips it (overflow other than visible, or paint
  // containment) to that ancestor's padding box, following containing blocks, so an absolutely positioned box escapes
  // ancestors below its positioned one and a fixed box escapes them all. null when nothing of it is drawn.
  const drawnRect = (el: Element): DOMRect | null => {
    const box = el.getBoundingClientRect();
    let [left, top, right, bottom] = [box.left, box.top, box.right, box.bottom];
    const own = getComputedStyle(el).position;
    let escaping = own === "absolute";
    if (own !== "fixed") {
      for (let n = el.parentElement; n && n !== document.documentElement; n = n.parentElement) {
        const s = getComputedStyle(n);
        const positioned = s.position !== "static";
        // Overflow doesn't apply to inline boxes or display: contents, and body's goes to the viewport when html's is visible.
        const clips = !/^(inline|contents)$/.test(s.display) && !(n === document.body && getComputedStyle(document.documentElement).overflow === "visible");
        if (clips && (!escaping || positioned)) {
          const c = n.getBoundingClientRect();
          const [x, y] = [c.left + n.clientLeft, c.top + n.clientTop];
          const paint = /paint|strict|content/.test(s.contain);
          if (paint || s.overflowX !== "visible") [left, right] = [Math.max(left, x), Math.min(right, x + n.clientWidth)];
          if (paint || s.overflowY !== "visible") [top, bottom] = [Math.max(top, y), Math.min(bottom, y + n.clientHeight)];
        }
        if (positioned) escaping = s.position === "absolute";
        if (s.position === "fixed") break;
      }
    }
    return new DOMRect(left, top, right - left, bottom - top);
  };
  const shown = (el: Element) => {
    if (el.closest("[hidden], template, .visually-hidden, .sr-only")) return false;
    // A closed details draws only its summary, though its other children keep the boxes they would have.
    if (el.closest("details:not([open]) > :not(summary)")) return false;
    const r = el.getBoundingClientRect();
    if (r.width < 2 || r.height < 2) return false;
    for (let n: Element | null = el; n && n !== document.documentElement; n = n.parentElement) {
      const s = getComputedStyle(n);
      if (s.display === "none" || s.visibility === "hidden" || Number(s.opacity) <= 0.05) return false;
    }
    return drawnRect(el) !== null;
  };
  const px = (value: string) => parseFloat(value) || 0;
  const all = [...document.body.querySelectorAll("*")].filter((el) => !el.closest("svg, script, style, template, head") || el.tagName === "svg");
  const visible = all.filter(shown);
  const visibleSet = new Set(visible);
  const hasText = (el: Element) => [...el.childNodes].some((n) => n.nodeType === 3 && n.textContent!.trim());

  // Colours as the browser resolves them, through a canvas, so every syntax (color-mix, oklch, a keyword) reads alike.
  const context = document.createElement("canvas").getContext("2d", { willReadFrequently: true })!;
  const colours = new Map<string, [number, number, number, number]>();
  const rgba = (colour: string): [number, number, number, number] => {
    const known = colours.get(colour);
    if (known) return known;
    context.clearRect(0, 0, 1, 1);
    context.fillStyle = "#000";
    context.fillStyle = colour;
    context.fillRect(0, 0, 1, 1);
    const [r, g, b, a] = context.getImageData(0, 0, 1, 1).data;
    const read: [number, number, number, number] = [r!, g!, b!, a! / 255];
    colours.set(colour, read);
    return read;
  };
  // Hue-free saturation and lightness (HSL's), from 0 to 1.
  const hsl = ([r, g, b]: number[]) => {
    const [max, min] = [Math.max(r!, g!, b!) / 255, Math.min(r!, g!, b!) / 255];
    const l = (max + min) / 2;
    const s = max === min ? 0 : (max - min) / (1 - Math.abs(2 * l - 1));
    return { s, l };
  };
  // The colour behind an element: the first ancestor's own fill, or null over a picture or a gradient, which no one
  // colour stands for.
  const backgroundOf = (el: Element): [number, number, number, number] | null => {
    for (let n: Element | null = el; n; n = n.parentElement) {
      const s = getComputedStyle(n);
      if (s.backgroundImage !== "none") return null;
      const fill = rgba(s.backgroundColor);
      if (fill[3] >= 0.5) return fill;
    }
    return matchMedia("(prefers-color-scheme: dark)").matches && /dark/.test(getComputedStyle(document.documentElement).colorScheme) ? [18, 18, 18, 1] : [255, 255, 255, 1];
  };
  // The actual solid surface, with translucent fills and group opacity composited over their ancestors. A picture,
  // gradient or filter that affects the result cannot be represented by one colour, so an edge over it is not guessed.
  const surfaces = new WeakMap<Element, [number, number, number] | null>();
  const surfaceOf = (el: Element): [number, number, number] | null => {
    const known = surfaces.get(el);
    if (known !== undefined) return known;
    const colour: [number, number, number] = [0, 0, 0];
    let alpha = 0;
    for (let n: Element | null = el; n; n = n.parentElement) {
      const s = getComputedStyle(n);
      if ((s.backgroundImage !== "none" && alpha < 0.999) || s.filter !== "none" || (s.backdropFilter && s.backdropFilter !== "none") || s.mixBlendMode !== "normal") {
        surfaces.set(el, null);
        return null;
      }
      const fill = rgba(s.backgroundColor);
      const weight = (1 - alpha) * fill[3];
      for (let i = 0; i < 3; i++) colour[i]! += fill[i]! * weight;
      alpha += weight;
      const opacity = Number(s.opacity);
      for (let i = 0; i < 3; i++) colour[i]! *= opacity;
      alpha *= opacity;
    }
    const canvas = matchMedia("(prefers-color-scheme: dark)").matches && /dark/.test(getComputedStyle(document.documentElement).colorScheme) ? 18 : 255;
    const result = colour.map((channel) => channel + canvas * (1 - alpha)) as [number, number, number];
    surfaces.set(el, result);
    return result;
  };
  const colourDistance = (a: number[], b: number[]) => Math.abs(a[0]! - b[0]!) + Math.abs(a[1]! - b[1]!) + Math.abs(a[2]! - b[2]!);
  const visibleInk = (colour: string, surface: number[]) => {
    const ink = rgba(colour);
    const drawn = surface.map((channel, i) => ink[i]! * ink[3] + channel * (1 - ink[3]));
    return colourDistance(drawn, surface) > 12;
  };
  const visibleBorder = (el: Element, side: "top" | "right" | "bottom" | "left", surface: number[]) => {
    const s = getComputedStyle(el);
    if (/none|hidden/.test(s.getPropertyValue(`border-${side}-style`)) || px(s.getPropertyValue(`border-${side}-width`)) < 0.5) return false;
    return visibleInk(s.getPropertyValue(`border-${side}-color`), surface);
  };
  const sideNames = ["top", "right", "bottom", "left"] as const;
  const visibleEdge = (el: Element, side: typeof sideNames[number], surface: number[]) => {
    if (visibleBorder(el, side, surface)) return true;
    const s = getComputedStyle(el);
    if (!/none|hidden/.test(s.outlineStyle) && px(s.outlineWidth) >= 0.5 && Math.abs(px(s.outlineOffset)) <= 1 && visibleInk(s.outlineColor, surface)) return true;
    const ring = /(?:^|,\s*)([a-z]+\([^)]*\))\s+0px 0px 0px ([\d.]+)px/.exec(s.boxShadow);
    return ring !== null && px(ring[2]!) >= 0.5 && visibleInk(ring[1]!, surface);
  };
  const gradientFades = (image: string) => {
    if (!/gradient\(/.test(image)) return false;
    const stops = image.match(/(?:rgba?|hsla?|oklch|lab|lch|color)\([^()]*\)|#[0-9a-f]{3,8}\b|\btransparent\b/gi) ?? [];
    if (stops.length < 2) return false;
    const alphas = stops.map((stop) => rgba(stop)[3]);
    return Math.max(...alphas) - Math.min(...alphas) > 0.05;
  };
  const pictureLike = (el: Element) => el.matches("img, video, canvas, picture, svg, [role=img]") || (getComputedStyle(el).backgroundImage.includes("url(") && !el.textContent!.trim());
  // A page behind a gradient or a picture has no one colour to differ from, so no fill is judged against it.
  const fillDiffers = (el: Element) => {
    const page = backgroundOf(document.body);
    if (!page) return false;
    const fill = rgba(getComputedStyle(el).backgroundColor);
    return fill[3] >= 0.5 && Math.abs(fill[0] - page[0]) + Math.abs(fill[1] - page[1]) + Math.abs(fill[2] - page[2]) > 12;
  };
  const filled = (el: Element) => pictureLike(el) || fillDiffers(el) || frameOf(el) !== null;
  // Whether a picture's top-left pixel is opaque. A picture from another site can't be read, so only a JPEG, which
  // has no clear pixels, counts.
  const opaqueCorner = (img: HTMLImageElement) => {
    if (!img.complete || !img.naturalWidth) return false;
    const canvas = document.createElement("canvas");
    [canvas.width, canvas.height] = [1, 1];
    const pen = canvas.getContext("2d")!;
    pen.drawImage(img, 0, 0, 1, 1, 0, 0, 1, 1);
    try {
      return pen.getImageData(0, 0, 1, 1).data[3]! >= 128;
    } catch {
      return /\.jpe?g(?:[?#]|$)/i.test(img.currentSrc);
    }
  };
  // A box with an edge of its own: a fill or a frame, or a picture that runs to its corner (a video, a canvas, a
  // background photo, or a picture with an opaque corner that fills its box). A drawing (an svg, an icon) or a logo
  // with clear corners has no corner to nest.
  const edged = (el: Element) => {
    if (fillDiffers(el) || frameOf(el) !== null) return true;
    const media = el.matches("picture") ? el.querySelector("img") : el;
    if (media instanceof HTMLVideoElement || media instanceof HTMLCanvasElement) return true;
    if (media instanceof HTMLImageElement) return !/contain|scale-down|none/.test(getComputedStyle(media).objectFit) && opaqueCorner(media);
    const art = /url\(\s*["']?([^"')]*)/.exec(getComputedStyle(el).backgroundImage);
    return art !== null && !el.textContent!.trim() && !/\.svg(?:[?#]|$)|^data:image\/svg/i.test(art[1]!);
  };
  // A box's frame: a border on every side, an outline, or a ring (a shadow with a spread and no blur). The width it draws.
  const frameOf = (el: Element): number | null => {
    const s = getComputedStyle(el);
    const sides = ["Top", "Right", "Bottom", "Left"] as const;
    const border = sides.every((side) => s[`border${side}Style`] !== "none" && px(s[`border${side}Width`]) >= 1 && rgba(s[`border${side}Color`])[3] >= 0.2);
    if (border) return px(s.borderTopWidth);
    if (s.outlineStyle !== "none" && px(s.outlineWidth) >= 1 && rgba(s.outlineColor)[3] >= 0.2) return px(s.outlineWidth);
    const ring = /(?:^|,)\s*(?:[a-z]+\([^)]*\)\s+)?0px 0px 0px ([1-9][\d.]*)px/.exec(s.boxShadow);
    return ring ? px(ring[1]!) : null;
  };
  const headingLevel = (el: Element) => (/^H[1-6]$/.test(el.tagName) ? Number(el.tagName[1]) : el.getAttribute("role") === "heading" ? Number(el.getAttribute("aria-level") ?? 2) : 0);
  const headings = visible.filter((el) => headingLevel(el) > 0);

  // giant-picture: a picture that leads a content item and outweighs its words. A page's own banner (in a header, or
  // above an h1) is a hero, not an item, and is left alone.
  for (const pic of visible.filter((el) => el.matches("img, video, canvas, svg, [role=img]") || (getComputedStyle(el).backgroundImage.includes("url(") && !el.textContent!.trim()))) {
    // A picture out of the flow is a layer drawn under or over its item (a backdrop, a map's lines), not one leading it.
    if (pic.closest("header, [role=banner], button, a[href] > *:only-child") || pic.parentElement?.closest("svg") || /absolute|fixed/.test(getComputedStyle(pic).position) || optedOut(pic, "giant-picture")) continue;
    const p = pic.getBoundingClientRect();
    if (p.height < pictureMin) continue;
    let item: Element | null = pic.parentElement;
    while (item && item !== document.body && !item.matches("main") && !headings.some((h) => item!.contains(h) && !h.contains(pic))) item = item.parentElement;
    // A figure's picture is its subject (a comic panel, a chart), however large; its caption describes it.
    if (!item || item === document.body || item.matches("main, figure")) continue;
    const titles = headings.filter((h) => item!.contains(h));
    const title = titles.find((h) => pic.compareDocumentPosition(h) & Node.DOCUMENT_POSITION_FOLLOWING);
    if (!title || titles.some((h) => headingLevel(h) === 1)) continue;
    const box = item.getBoundingClientRect();
    const rest = box.height - p.height;
    // A banner (near twice as wide as tall or wider) is scenery; a picture of the work itself, a screenshot say, is
    // squarer, and the work may be as big as it likes.
    if (p.width / p.height >= 1.8 && p.height / box.height > pictureShare && p.height > rest * pictureRatio && p.width >= box.width * 0.75) {
      issues.push({
        ref: ref(pic),
        rule: "giant-picture",
        element: `${describe(pic)}${quoted(pic)} in ${describe(item)}${quoted(title)}`,
        detail: `the picture is ${Math.round(p.width)}×${Math.round(p.height)}, ${Math.round((p.height / box.height) * 100)}% of its item's height and ${(p.height / Math.max(1, rest)).toFixed(1)} times its words'`,
      });
    }
  }

  // cramped-heading: a heading (with the icon on its row) too close to a picture or a filled or framed box beside it,
  // each measured by the part of it that is drawn.
  // A fixed layer that covers the window (a sheet's scrim, a backdrop) is drawn behind its overlay, not laid out above it,
  // and neither is a popover, a menu, a tooltip or a sheet floating over a heading that isn't in it, nor the page under one
  // a heading floats on.
  const floatingLayer = (el: Element) => el.closest("[popover], [data-ouro=popover], [data-ouro=sheet]");
  const windowLayer = (el: Element) => {
    if (getComputedStyle(el).position !== "fixed") return false;
    const r = el.getBoundingClientRect();
    return r.width >= innerWidth * 0.9 && r.height >= innerHeight * 0.9;
  };
  // A row measured by what its children draw: the union of its shown children's drawn rects and of its text, not the row's
  // own box. So the row's padding, border and fill are room above its heading, as a padded box's padding is for a heading
  // in it, and a child pulled up over the padding is drawn there. Hidden children draw nothing, so they count for nothing.
  // The heading is one of the row's shown children, so the union always holds it.
  const drawnContent = (row: Element): DOMRect => {
    let [left, top, right, bottom] = [Infinity, Infinity, -Infinity, -Infinity];
    for (const node of row.childNodes) {
      let box: DOMRect | null = null;
      if (node instanceof Element) box = shown(node) ? drawnRect(node) : null;
      else if (node.nodeType === Node.TEXT_NODE && node.textContent!.trim()) {
        const text = document.createRange();
        text.selectNodeContents(node);
        box = text.getBoundingClientRect();
      }
      if (!box) continue;
      [left, top] = [Math.min(left, box.left), Math.min(top, box.top)];
      [right, bottom] = [Math.max(right, box.right), Math.max(bottom, box.bottom)];
    }
    return new DOMRect(left, top, right - left, bottom - top);
  };
  // A layer hidden from readers that takes no presses (a window's corner overlay) draws only its edge, never a box a heading sits below.
  const decoration = (el: Element) => el.matches("[aria-hidden=true]") && getComputedStyle(el).pointerEvents === "none";
  const editorSelector = 'textarea, select, input:not([type="hidden"]), [role="textbox"], [contenteditable="true"]';
  const filledByEditor = (frame: Element, editors: Element[]) => {
    const i = frame.getBoundingClientRect();
    return editors.some((el) => {
      const r = el.getBoundingClientRect();
      let region = el;
      while (region.parentElement && region.parentElement !== frame) region = region.parentElement;
      const box = region.getBoundingClientRect();
      const share = el.matches('textarea, [role="textbox"], [contenteditable="true"]') ? 0.3 : 0.35;
      return r.width >= i.width / 2 && (r.height >= i.height * share
        || (box.height >= i.height * share && !region.querySelector("p, article, section")));
    });
  };
  const blocks = visible.filter((el) => {
    const r = drawnRect(el)!;
    return r.width >= 48 && r.height >= 48 && filled(el) && !windowLayer(el) && !decoration(el);
  });
  for (const heading of headings) {
    if (optedOut(heading, "cramped-heading")) continue;
    const parent = heading.parentElement!;
    const ps = getComputedStyle(parent);
    const size = px(getComputedStyle(heading).fontSize);
    const onRow = /flex/.test(ps.display) && !ps.flexDirection.startsWith("column") && [...parent.children].every((c) => c === heading || c.getBoundingClientRect().height <= size * 2.5);
    const row = onRow ? parent : heading;
    const r = onRow ? drawnContent(parent) : drawnRect(heading)!;
    let worst: { block: Element; gap: number; need: number } | null = null;
    for (const block of blocks) {
      if (block.contains(row) || row.contains(block) || floatingLayer(block)?.contains(row) === false || floatingLayer(row)?.contains(block) === false) continue;
      const b = drawnRect(block)!;
      const across = Math.min(r.right, b.right) - Math.max(r.left, b.left);
      if (across < Math.min(r.width, b.width) * 0.3 || b.bottom > r.top + 2) continue;
      // The same item: the smallest box holding both holds no other heading, and is no page-wide container.
      let common: Element = block.parentElement!;
      while (!common.contains(row)) common = common.parentElement!;
      const sameItem = !common.matches("body, main") && headings.every((h) => h === heading || !common.contains(h));
      const need = Math.max(8, size * (sameItem ? headingRoom / 2 : headingRoom));
      const gap = r.top - b.bottom;
      if (gap < need && (!worst || gap < worst.gap)) worst = { block, gap, need };
    }
    if (worst) {
      issues.push({
        ref: ref(row),
        rule: "cramped-heading",
        element: `${describe(heading)}${quoted(heading)}`,
        detail: `${Math.max(0, Math.round(worst.gap))}px below ${describe(worst.block)}; a ${Math.round(size)}px heading needs ${Math.round(worst.need)}px`,
      });
    }
  }

  // nested-frame: a frame hugging a frame, a lighter framed surface inside one, or corners that don't nest. An Ouro
  // surface layer is its parent's own paint, never a frame inside it.
  const isLayer = (el: Element) => el.hasAttribute("data-ouro-surface") || el.hasAttribute("data-ouro-avatar-surface");
  const framed = visible.filter((el) => frameOf(el) !== null);
  const reported = new Set<Element>();
  for (const outer of framed) {
    if (optedOut(outer, "nested-frame")) continue;
    const o = outer.getBoundingClientRect();
    for (const inner of framed) {
      if (inner === outer || !outer.contains(inner) || reported.has(inner) || isLayer(inner) || optedOut(inner, "nested-frame")) continue;
      const i = inner.getBoundingClientRect();
      const drawn = drawnRect(inner)!;
      if (i.width < 48 || i.height < 32 || drawn.width < 2 || drawn.height < 2) continue;
      const insets = [i.top - o.top, o.right - i.right, o.bottom - i.bottom, i.left - o.left];
      const hugs = insets.every((d) => d >= -1 && d <= hugPx);
      const inside = Math.min(drawn.right, o.right) - Math.max(drawn.left, o.left) > 1
        && Math.min(drawn.bottom, o.bottom) - Math.max(drawn.top, o.top) > 1;
      let lighter = false;
      if (!hugs && inside && !inner.matches("button, input, select, textarea, [role=button], [role=combobox]") && rgba(getComputedStyle(inner).backgroundColor)[3] > 0) {
        const [surface, behind] = [surfaceOf(inner), surfaceOf(inner.parentElement!)];
        if (surface && behind && colourDistance(surface, behind) > 12 && hsl(surface).l > hsl(behind).l) {
          const editors = [...inner.querySelectorAll(editorSelector)].filter((el) => visibleSet.has(el));
          const noHeading = !inner.querySelector("h1, h2, h3, h4, h5, h6, [role=heading]");
          const fillsField = filledByEditor(inner, editors);
          const flexItems = (parent: Element): Element[] => [...parent.children].flatMap((el) =>
            getComputedStyle(el).display === "contents" ? flexItems(el) : visibleSet.has(el) ? [el] : []);
          const style = getComputedStyle(inner);
          const items = noHeading && editors.some((el) => el.matches('[role="combobox"]')) && /flex/.test(style.display) && style.flexWrap !== "nowrap"
            ? flexItems(inner) : [];
          const holdsEditor = (el: Element) => editors.some((editor) => el === editor || el.contains(editor));
          const isChip = (el: Element) => !holdsEditor(el)
            && (rgba(getComputedStyle(el).backgroundColor)[3] > 0 || frameOf(el) !== null || el.querySelector('button, [role="button"]') !== null);
          const chipLayout = items.some(isChip)
            && items.every((el) => holdsEditor(el) || isChip(el) || el.matches('button, [role="button"]')
              || (!el.textContent?.trim() && el.querySelector("svg") !== null));
          const boxes = chipLayout ? items.map((el) => el.getBoundingClientRect()) : [];
          const fillsChips = boxes.length > 0
            && Math.max(...boxes.map((r) => r.right)) - Math.min(...boxes.map((r) => r.left)) >= i.width / 2
            && Math.max(...boxes.map((r) => r.bottom)) - Math.min(...boxes.map((r) => r.top)) >= i.height * 0.35;
          const fieldFrame = noHeading && (fillsField || fillsChips || (inner instanceof HTMLLabelElement && inner.control !== null));
          const media = [...inner.querySelectorAll("img, video, canvas, svg")].flatMap((el) => {
            const r = visibleSet.has(el) ? drawnRect(el) : null;
            if (!r) return [];
            const box = { left: Math.max(r.left, drawn.left), right: Math.min(r.right, drawn.right), top: Math.max(r.top, drawn.top), bottom: Math.min(r.bottom, drawn.bottom) };
            return box.right > box.left && box.bottom > box.top ? [box] : [];
          });
          const cuts = [...new Set(media.flatMap(({ left, right }) => [left, right]))].sort((a, b) => a - b);
          let covered = 0;
          for (let x = 1; x < cuts.length; x++) {
            const left = cuts[x - 1]!, right = cuts[x]!;
            const spans = media.filter((r) => r.left < right && r.right > left).sort((a, b) => a.top - b.top);
            let bottom = drawn.top;
            for (const span of spans) {
              covered += (right - left) * Math.max(0, span.bottom - Math.max(bottom, span.top));
              bottom = Math.max(bottom, span.bottom);
            }
          }
          const caption = [inner, ...inner.querySelectorAll("*")].some((el) =>
            visibleSet.has(el) && hasText(el) && !el.closest('button, [role="button"]'));
          const mediaFrame = noHeading && !caption && covered >= drawn.width * drawn.height * 0.8;
          lighter = !fieldFrame && !mediaFrame && sideNames.some((side) => {
            const edgeDrawn = side === "top" ? drawn.top <= i.top + 0.5
              : side === "right" ? drawn.right >= i.right - 0.5
                : side === "bottom" ? drawn.bottom >= i.bottom - 0.5
                  : drawn.left <= i.left + 0.5;
            return edgeDrawn && visibleEdge(inner, side, surface);
          });
        }
      }
      if (hugs || lighter) {
        reported.add(inner);
        const detail = hugs
          ? `a frame drawn ${Math.round(Math.max(...insets))}px inside another: a double border`
          : "a lighter framed surface inside another frame: remove its border and use a step between theme surface tokens";
        issues.push({ ref: ref(inner), rule: "nested-frame", element: `${describe(inner)} in ${describe(outer)}`, detail });
      }
    }
  }
  // A radius as drawn: CSS shrinks one larger than half the box (a pill's 9999px) to that half.
  const radiusOf = (el: Element) => {
    const r = el.getBoundingClientRect();
    return Math.min(px(getComputedStyle(el).borderTopLeftRadius), r.width / 2, r.height / 2);
  };
  for (const outer of legacyCorners ? visible : []) {
    const os = getComputedStyle(outer);
    const radius = radiusOf(outer);
    // Only a corner people see: a visible frame or fill, which doesn't clip what is in it, around a child near enough
    // its corner (under half the radius in) for the two curves to read as one shape.
    if (radius < 6 || /hidden|clip/.test(os.overflow) || !filled(outer) || optedOut(outer, "nested-frame")) continue;
    const o = outer.getBoundingClientRect();
    for (const inner of outer.children) {
      if (reported.has(inner) || isLayer(inner) || optedOut(inner, "nested-frame") || !shown(inner) || !edged(inner)) continue;
      const i = inner.getBoundingClientRect();
      const inset = Math.max(0, Math.min(i.top - o.top, i.left - o.left));
      if (inset >= radius / 2) continue;
      const own = radiusOf(inner);
      const want = Math.max(0, radius - inset);
      if (Math.abs(own - want) > Math.max(2, radius * 0.25)) {
        reported.add(inner);
        issues.push({
          ref: ref(inner),
          rule: "nested-frame",
          element: `${describe(inner)} in ${describe(outer)}`,
          detail: `corner radius ${Math.round(own)}px, ${Math.round(inset)}px inside a ${Math.round(radius)}px corner: the corners nest at ${Math.round(want)}px`,
        });
      }
    }
  }

  // doubled-line: two dividing lines side by side where one would separate. A line is a border on some sides of a box
  // (a divider), a hairline box (an hr, a separator, a fill 3px thick or less) or one edge of a frame. Two frames' edges
  // are neighbours, as chips in a row are, so a pair needs a divider in it. Lines that share pixels draw as one, a table
  // whose borders collapse draws each shared edge once, and a thick coloured edge on one side is an accent (an event's
  // stripe, a quote's bar), not a divider.
  type Line = { el: Element; across: boolean; near: number; far: number; from: number; to: number; colour: string };
  const lines: Line[] = [];
  const dividers = new Set<Element>();
  const seen = (colour: string, el: Element) => {
    const [c, behind] = [rgba(colour), backgroundOf(el.parentElement!) ?? [255, 255, 255, 1]];
    return c[3] >= 0.2 && Math.abs(c[0] - behind[0]!) + Math.abs(c[1] - behind[1]!) + Math.abs(c[2] - behind[2]!) > 12;
  };
  // Whether an unfaded layer with an opaque fill lies between `el` and the line `over` it is drawn over, outside the line's
  // own ancestors (a sheet over the line), hiding the line whatever tinted, blurred or washed parts (a badge, a row, a
  // button's state layer) are drawn on it. Outermost first: a faded layer shows what is under it, and so does everything
  // drawn on it.
  const layerBetween = (el: Element, over: Element): boolean => {
    const layers: Element[] = [];
    for (let n: Element | null = el; n && !n.contains(over); n = n.parentElement) layers.push(n);
    for (const n of layers.reverse()) {
      const s = getComputedStyle(n);
      if (s.opacity !== "1") return false;
      if (rgba(s.backgroundColor)[3] >= 0.999) return true;
    }
    return false;
  };
  // Whether `el` truly hides what it is drawn over: a fully opaque fill (alpha 1), no backdrop-filter and effective
  // opacity 1 up its own ancestor chain, or, given the line `over`, an opaque layer between them. A glass or translucent
  // cover (a see-through fill, a blur, or a faded ancestor) still shows a line through it, so it is left alone.
  const opaqueCover = (el: Element, over?: Element): boolean => {
    if (over && layerBetween(el, over)) return true;
    for (let n: Element | null = el; n; n = n.parentElement) {
      const s = getComputedStyle(n);
      if (s.opacity !== "1" || s.backdropFilter !== "none" || s.backgroundImage !== "none") return false;
      const fill = rgba(s.backgroundColor);
      if (fill[3] >= 0.999) return true;
      if (fill[3] > 0) return false;
    }
    /* istanbul ignore next @preserve -- body always carries an opaque bg-background fill (app.css's base layer), so the loop above always returns there or sooner */
    return true;
  };
  // Whether `el` is positioned at (x, y) on paper but a scrollable ancestor's overflow cuts it off there, so nothing of
  // `el` is actually painted at that point: a hit test there lands on whatever else is on the page, not a cover of
  // `el`, and that unrelated element's own opacity says nothing about whether `el` can be seen through it. Given the
  // element `beside` it, only `el`'s own scrollers count: those below the nearest ancestor the two share.
  const clippedAway = (el: Element, x: number, y: number, beside?: Element): boolean => {
    for (let n = el.parentElement; n && !n.contains(beside ?? null); n = n.parentElement) {
      const s = getComputedStyle(n);
      if (!/hidden|auto|scroll|clip/.test(s.overflow + s.overflowX + s.overflowY)) continue;
      const r = n.getBoundingClientRect();
      if (x < r.left || x >= r.right || y < r.top || y >= r.bottom) return true;
    }
    return false;
  };
  // Whether `top` paints above `el`: the z-order of the two branches under their nearest shared ancestor, a later
  // sibling winning a tie. A bar the line's own layer sits above hides nothing, however its box lies on the page.
  const paintsAbove = (top: Element, el: Element): boolean => {
    const chain = (n: Element) => { const up: Element[] = []; for (let c: Element | null = n; c; c = c.parentElement) up.push(c); return up; };
    const [a, b] = [chain(top), chain(el)];
    const shared = a.find((n) => b.includes(n));
    /* istanbul ignore next @preserve -- both are inside body, which they share */
    if (!shared) return true;
    const level = (up: Element[]) => {
      const branch = up.slice(0, up.indexOf(shared));
      let key = -0.5;
      for (const n of branch) {
        const s = getComputedStyle(n);
        const positioned = s.position !== "static";
        const z = s.zIndex === "auto" ? NaN : Number(s.zIndex);
        const context = (positioned && !Number.isNaN(z)) || s.position === "fixed" || s.position === "sticky" || s.opacity !== "1" || s.isolation === "isolate";
        if (context) key = Number.isNaN(z) ? 0 : z;
        else if (positioned && key === -0.5) key = 0;
      }
      return { key, node: branch[branch.length - 1]! };
    };
    const [x, y] = [level(a), level(b)];
    if (x.key !== y.key) return x.key > y.key;
    return !!(y.node.compareDocumentPosition(x.node) & Node.DOCUMENT_POSITION_FOLLOWING);
  };
  // A hairline under 2px is too thin for `visible`, which wants a box a person can see whole, so it is found on its own.
  const thin = all.filter((el) => {
    const r = el.getBoundingClientRect();
    return Math.min(r.width, r.height) > 0 && Math.min(r.width, r.height) < 2 && Math.max(r.width, r.height) >= 16 && el.checkVisibility({ opacityProperty: true, visibilityProperty: true });
  });
  for (const el of [...visible, ...thin]) {
    const table = el.closest("table");
    if (isLayer(el) || optedOut(el, "doubled-line") || (table && getComputedStyle(table).borderCollapse === "collapse")) continue;
    const s = getComputedStyle(el);
    const b = el.getBoundingClientRect();
    const d = drawnRect(el)!;
    if (Math.min(b.width, b.height) <= 3 && Math.max(b.width, b.height) >= 16 && (el.matches("hr") || seen(s.backgroundColor, el))) {
      const across = b.width > b.height;
      dividers.add(el);
      const colour = el.matches("hr") ? s.borderTopColor : s.backgroundColor;
      lines.push(across ? { el, across, near: b.top, far: b.bottom, from: d.left, to: d.right, colour } : { el, across, near: b.left, far: b.right, from: d.top, to: d.bottom, colour });
      continue;
    }
    const edges = {
      Top: { across: true, near: b.top, from: d.left, to: d.right, drawn: d.top <= b.top + 0.5 },
      Bottom: { across: true, near: b.bottom, from: d.left, to: d.right, drawn: d.bottom >= b.bottom - 0.5 },
      Left: { across: false, near: b.left, from: d.top, to: d.bottom, drawn: d.left <= b.left + 0.5 },
      Right: { across: false, near: b.right, from: d.top, to: d.bottom, drawn: d.right >= b.right - 0.5 },
    };
    const sides = (Object.keys(edges) as (keyof typeof edges)[]).filter((side) => {
      const [width, colour] = [px(s[`border${side}Width`]), s[`border${side}Color`]];
      const accent = width >= 2 && hsl(rgba(colour)).s >= 0.25;
      return !/none|hidden/.test(s[`border${side}Style`]) && width >= 0.5 && seen(colour, el) && !accent;
    });
    if (sides.length < 4) dividers.add(el);
    for (const side of sides.filter((side) => edges[side].drawn)) {
      const { across, near, from, to } = edges[side];
      // A bottom or right border is drawn inside the box's far edge.
      const width = px(s[`border${side}Width`]);
      const start = side === "Bottom" || side === "Right" ? near - width : near;
      lines.push({ el, across, near: start, far: start + width, from, to, colour: s[`border${side}Color`] });
    }
  }
  const paired = new Set<Element>();
  const bars = visible.filter((el) => /sticky|fixed/.test(getComputedStyle(el).position) && rgba(getComputedStyle(el).backgroundColor)[3] >= 0.9);
  for (const across of [true, false]) {
    const run = lines.filter((l) => l.across === across).sort((a, b) => a.near - b.near);
    for (const [i, a] of run.entries()) {
      for (const b of run.slice(i + 1)) {
        const gap = b.near - a.far;
        if (gap > lineGapPx) break;
        const overlap = Math.min(a.to, b.to) - Math.max(a.from, b.from);
        const pair = a.el !== b.el && gap >= 0 && (dividers.has(a.el) || dividers.has(b.el)) && !paired.has(a.el) && !paired.has(b.el);
        if (!pair || overlap < Math.max(24, Math.min(a.to - a.from, b.to - b.from) * 0.5)) continue;
        // A strong line beside a faint one (an event's outline above a pale hour rule) reads as two things, not one line
        // drawn twice: the contrast of each against what it is drawn on, 3 or more against under 1.5, tells them apart.
        const strength = (l: Line) => {
          const [c, behind] = [rgba(l.colour), backgroundOf(l.el.parentElement!) ?? [255, 255, 255, 1]];
          const lum = (rgb: number[]) => {
            const [r, g, b] = rgb.map((v) => { const x = v / 255; return x <= 0.03928 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4; });
            return 0.2126 * r! + 0.7152 * g! + 0.0722 * b!;
          };
          const shown = [0, 1, 2].map((i) => c[i]! * c[3] + behind[i]! * (1 - c[3]));
          const [x, y] = [lum(shown), lum(behind)];
          return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05);
        };
        const [weak, strong] = [strength(a), strength(b)].sort((x, y) => x - y);
        if (weak! < 1.5 && strong! >= 3) continue;
        // Each line has to be on top where they run together: one under a sticky bar or an opaque layer isn't seen, but
        // a glass or translucent one still shows it. Off the screen nothing can be hit, so only the page's sticky and
        // fixed bars are looked for there. A hit test lands on a whole pixel, so the line is tried at the pixels its
        // edge and its middle round to.
        const onTop = (l: Line) =>
          [0.25, 0.5, 0.75].every((t) => {
            const along = Math.max(a.from, b.from) + overlap * t;
            const tries = [Math.ceil(l.near), Math.floor((l.near + l.far) / 2)].map((at) => (across ? [along, at] : [at, along]) as [number, number]);
            const [x, y] = tries[0]!;
            const under = bars.find((bar) => {
              const r = bar.getBoundingClientRect();
              return !bar.contains(l.el) && paintsAbove(bar, l.el) && x > r.left && x < r.right && y >= r.top && y < r.bottom;
            });
            const offScreen = x < 0 || y < 0 || x >= innerWidth || y >= innerHeight;
            // A translucent first bar may have an opaque layer above it.
            if (under && (offScreen || opaqueCover(under))) return !clippedAway(l.el, x, y) && !opaqueCover(under);
            return (
              offScreen ||
              tries.some(([hx, hy]) => {
                const hit = document.elementFromPoint(hx, hy);
                // A pointer-pass-through line can hit its painted ancestor, not a cover.
                return hit !== null && (
                  l.el.contains(hit) ||
                  (!clippedAway(l.el, hx, hy) && (!opaqueCover(hit, l.el) || (under !== undefined && hit.contains(l.el))))
                );
              })
            );
          });
        if (!onTop(a) || !onTop(b)) continue;
        // Two lines in separate scrollers (a page's, a sheet's) are never drawn together where either one's own scroller
        // cuts it off, which off the screen no hit test can tell; two in one scroller are still judged wherever they lie,
        // as they scroll into view together.
        const middle = Math.max(a.from, b.from) + overlap / 2;
        const cutOff = (l: Line, other: Line) => clippedAway(l.el, across ? middle : l.near, across ? l.near : middle, other.el);
        if (cutOff(a, b) || cutOff(b, a)) continue;
        const [first, second] = a.el.compareDocumentPosition(b.el) & Node.DOCUMENT_POSITION_FOLLOWING ? [a.el, b.el] : [b.el, a.el];
        paired.add(a.el).add(b.el);
        issues.push({ ref: ref(second), rule: "doubled-line", element: `${describe(first)} and ${describe(second)}`, detail: `two ${across ? "horizontal" : "vertical"} lines ${Math.round(gap)}px apart where one separates: keep one, or space them apart` });
      }
    }
  }

  // cut-off-edge: a scrollable row that crosses the scrollport's edge into an indistinguishable surface. Read the
  // current position without scrolling it, and judge only an edge the viewport and clipping ancestors actually show.
  for (const el of visible) {
    if (!(el instanceof HTMLElement) || optedOut(el, "cut-off-edge")) continue;
    const s = getComputedStyle(el);
    const scrollX = /auto|scroll/.test(s.overflowX) && el.scrollWidth > el.clientWidth + 1;
    const scrollY = /auto|scroll/.test(s.overflowY) && el.scrollHeight > el.clientHeight + 1;
    const mask = s.maskImage || "none";
    if ((!scrollX && !scrollY) || (mask !== "none" && (!/gradient\(/.test(mask) || gradientFades(mask)))) continue;
    if (el.tabIndex >= 0 && el.children.length === 1 && el.firstElementChild?.matches("img, video, canvas")) continue;
    const surface = surfaceOf(el);
    if (!surface) continue;
    const box = el.getBoundingClientRect();
    const drawn = drawnRect(el)!;
    const scaleX = box.width / (el.offsetWidth || box.width);
    const scaleY = box.height / (el.offsetHeight || box.height);
    const left = box.left + el.clientLeft * scaleX;
    const top = box.top + el.clientTop * scaleY;
    const right = left + el.clientWidth * scaleX;
    const bottom = top + el.clientHeight * scaleY;
    const content = [...el.querySelectorAll("*")].filter((child) => {
      if (!child.checkVisibility({ opacityProperty: true, visibilityProperty: true })) return false;
      const cs = getComputedStyle(child);
      return hasText(child) || child.matches("img, video, canvas, svg, input, textarea, button, [role=row], li") || rgba(cs.backgroundColor)[3] > 0 || frameOf(child) !== null;
    });
    const textRects = [...el.childNodes].filter((node) => node.nodeType === Node.TEXT_NODE && node.textContent?.trim()).flatMap((node) => {
      const range = document.createRange();
      range.selectNode(node);
      return [...range.getClientRects()];
    });
    const enclosingEdge = (side: typeof sideNames[number], edge: number) => {
      for (let n = el.parentElement; n; n = n.parentElement) {
        const r = n.getBoundingClientRect();
        const sx = r.width / (n.offsetWidth || r.width);
        const sy = r.height / (n.offsetHeight || r.height);
        const x = r.left + n.clientLeft * sx;
        const y = r.top + n.clientTop * sy;
        const onEdge = side === "top" ? y : side === "bottom" ? y + n.clientHeight * sy : side === "left" ? x : x + n.clientWidth * sx;
        if (Math.abs(onEdge - edge) <= 1 && visibleEdge(n, side, surfaceOf(n) ?? surface)) return true;
      }
      return false;
    };
    const cut = sideNames.filter((side) => {
      const horizontal = side === "top" || side === "bottom";
      if (horizontal ? !scrollY : !scrollX) return false;
      const edge = side === "top" ? top : side === "right" ? right : side === "bottom" ? bottom : left;
      const limit = horizontal ? innerHeight : innerWidth;
      if (edge <= 1 || edge >= limit - 1 || visibleEdge(el, side, surface) || enclosingEdge(side, edge)) return false;
      if ((side === "top" && drawn.top > edge + 1) || (side === "bottom" && drawn.bottom < edge - 1)
        || (side === "left" && drawn.left > edge + 1) || (side === "right" && drawn.right < edge - 1)) return false;
      const crosses = (r: DOMRect) => horizontal
        ? r.top < edge - 0.5 && r.bottom > edge + 0.5 && r.right > left && r.left < right
        : r.left < edge - 0.5 && r.right > edge + 0.5 && r.bottom > top && r.top < bottom;
      const clippedBefore = (child: Element) => {
        let escaping = getComputedStyle(child).position === "absolute";
        for (let n = child.parentElement; n && n !== el; n = n.parentElement) {
          const style = getComputedStyle(n);
          const positioned = style.position !== "static";
          const clips = !/^(inline|contents)$/.test(style.display) && (!escaping || positioned);
          if (clips && (/paint|strict|content/.test(style.contain) || (horizontal ? style.overflowY : style.overflowX) !== "visible")) {
            const r = n.getBoundingClientRect();
            const scale = horizontal ? r.height / (n.offsetHeight || r.height) : r.width / (n.offsetWidth || r.width);
            const near = horizontal ? r.top + n.clientTop * scale : r.left + n.clientLeft * scale;
            const far = near + (horizontal ? n.clientHeight : n.clientWidth) * scale;
            if (side === "top" || side === "left" ? near >= edge - 0.5 : far <= edge + 0.5) return true;
          }
          if (positioned) escaping = style.position === "absolute";
          if (style.position === "fixed") break;
        }
        return false;
      };
      const crossing = textRects.some(crosses) || content.some((child) => {
        const r = child.getBoundingClientRect();
        const d = drawnRect(child)!;
        if (d.width < 1 || d.height < 1) return false;
        return crosses(r) && !clippedBefore(child) && (horizontal ? d.top <= edge + 1 && d.bottom >= edge - 1 : d.left <= edge + 1 && d.right >= edge - 1);
      });
      if (!crossing) return false;
      const unclear = [0.25, 0.5, 0.75].some((share) => {
        const along = horizontal ? left + (right - left) * share : top + (bottom - top) * share;
        const direction = side === "top" || side === "left" ? -1 : 1;
        const [ix, iy] = horizontal ? [along, edge - direction * 2] : [edge - direction * 2, along];
        const [ox, oy] = horizontal ? [along, edge + direction * 2] : [edge + direction * 2, along];
        const inside = document.elementFromPoint(ix, iy);
        const outside = document.elementFromPoint(ox, oy);
        if (!inside || !el.contains(inside) || !outside || el.contains(outside)) return false;
        const opposite = side === "top" ? "bottom" : side === "bottom" ? "top" : side === "left" ? "right" : "left";
        for (let neighbour: Element | null = outside; neighbour && !neighbour.contains(el); neighbour = neighbour.parentElement) {
          const r = neighbour.getBoundingClientRect();
          const border = side === "top" ? r.bottom : side === "bottom" ? r.top : side === "left" ? r.right : r.left;
          if (Math.abs(border - edge) <= 1 && visibleBorder(neighbour, opposite, surfaceOf(neighbour) ?? surface)) return false;
        }
        let painted: Element = inside;
        while (painted !== el) {
          const r = painted.getBoundingClientRect();
          const width = horizontal ? r.width : r.height;
          const span = horizontal ? right - left : bottom - top;
          const style = getComputedStyle(painted);
          if (width >= span * 0.9 && (rgba(style.backgroundColor)[3] > 0 || style.backgroundImage !== "none")) break;
          painted = painted.parentElement!;
        }
        const within = surfaceOf(painted);
        const beyond = surfaceOf(outside);
        return within !== null && beyond !== null && colourDistance(within, beyond) <= 12;
      });
      if (!unclear) return false;
      const fade = visible.some((candidate) => {
        if (candidate === el || candidate.contains(el) || !el.parentElement?.contains(candidate)) return false;
        const cs = getComputedStyle(candidate);
        if (!/absolute|fixed|sticky/.test(cs.position) || (!gradientFades(cs.backgroundImage) && !gradientFades(cs.maskImage))) return false;
        const z = Number.parseFloat(cs.zIndex);
        const scrollZ = Number.parseFloat(s.zIndex);
        if (z < 0 || (!(el.compareDocumentPosition(candidate) & Node.DOCUMENT_POSITION_FOLLOWING) && !(z > (Number.isFinite(scrollZ) ? scrollZ : 0)))) return false;
        const r = drawnRect(candidate)!;
        const overlap = horizontal ? Math.min(r.right, right) - Math.max(r.left, left) : Math.min(r.bottom, bottom) - Math.max(r.top, top);
        if (overlap < (horizontal ? right - left : bottom - top) / 2) return false;
        if (side === "top") return r.top <= edge + 1 && r.bottom > edge + 1;
        if (side === "bottom") return r.top < edge - 1 && r.bottom >= edge - 1;
        if (side === "left") return r.left <= edge + 1 && r.right > edge + 1;
        return r.left < edge - 1 && r.right >= edge - 1;
      });
      const pseudoFade = (() => {
        for (let owner = el.parentElement; owner; owner = owner.parentElement) {
          if (getComputedStyle(owner).position === "static") continue;
          const box = owner.getBoundingClientRect();
          const sx = box.width / (owner.offsetWidth || box.width);
          const sy = box.height / (owner.offsetHeight || box.height);
          for (const pseudo of ["::before", "::after"]) {
            const style = getComputedStyle(owner, pseudo);
            if (style.content === "none" || style.display === "none" || style.visibility !== "visible"
              || style.position !== "absolute" || Number(style.opacity) <= 0.05 || !gradientFades(style.backgroundImage)) continue;
            const z = Number.parseFloat(style.zIndex);
            const scrollZ = Number.parseFloat(s.zIndex);
            if (z < 0 || (Number.isFinite(scrollZ) && !(z > scrollZ))) continue;
            const x = box.left + px(style.left) * sx;
            const y = box.top + px(style.top) * sy;
            const r = { left: x, right: x + px(style.width) * sx, top: y, bottom: y + px(style.height) * sy };
            const overlap = horizontal ? Math.min(r.right, right) - Math.max(r.left, left) : Math.min(r.bottom, bottom) - Math.max(r.top, top);
            if (overlap < (horizontal ? right - left : bottom - top) / 2) continue;
            if (side === "top" && r.top <= edge + 1 && r.bottom > edge + 1) return true;
            if (side === "bottom" && r.top < edge - 1 && r.bottom >= edge - 1) return true;
            if (side === "left" && r.left <= edge + 1 && r.right > edge + 1) return true;
            if (side === "right" && r.left < edge - 1 && r.right >= edge - 1) return true;
          }
        }
        return false;
      })();
      return !fade && !pseudoFade;
    });
    if (cut.length) {
      issues.push({
        ref: ref(el),
        rule: "cut-off-edge",
        element: describe(el),
        detail: `content is clipped at the ${cut.join(" and ")} into the same surface: use a step between theme surface tokens`,
      });
    }
  }

  // pane-edge: sibling regions with a shared edge, not small controls or cards spaced apart. A separator can be a
  // border on either pane or a hairline between them; a colour step without that line is the intended separation.
  for (const parent of [document.body, ...visible]) {
    const ps = getComputedStyle(parent);
    const children = [...parent.children].filter((el) => visibleSet.has(el) && !isLayer(el));
    if (children.length < 2 || parent.matches("ul, ol, table, thead, tbody, tfoot, tr, [role=list], [role=row]")) continue;
    const panes = children.flatMap((el) => {
      const box = el.getBoundingClientRect();
      if (box.width < 80 || box.height < 80 || el.matches("button, input, select, textarea, [role=button]")) return [];
      const r = drawnRect(el)!;
      return r.width >= 80 && r.height >= 80 ? [{ el, r }] : [];
    });
    if (panes.length < 2) continue;
    if (!/flex|grid/.test(ps.display) && !panes.some(({ el }) => el.matches("aside, main, nav, [role=main], [role=complementary], [role=navigation]")) && !panes.some(({ el }) => {
      const style = getComputedStyle(el);
      return rgba(style.backgroundColor)[3] > 0 || style.backgroundImage !== "none"
        || sideNames.some((side) => px(style.getPropertyValue(`border-${side}-width`)) >= 0.5);
    })) continue;
    const gridPeers = /grid/.test(ps.display) ? children.map((el) => el.getBoundingClientRect()) : [];
    for (const [index, { el: a, r: ar }] of panes.entries()) {
      for (const { el: b, r: br } of panes.slice(index + 1)) {
        if (optedOut(a, "pane-edge") || optedOut(b, "pane-edge")) continue;
        const directions = [
          { first: a, second: b, f: ar, s: br, side: "right" as const, other: "left" as const, across: false },
          { first: b, second: a, f: br, s: ar, side: "right" as const, other: "left" as const, across: false },
          { first: a, second: b, f: ar, s: br, side: "bottom" as const, other: "top" as const, across: true },
          { first: b, second: a, f: br, s: ar, side: "bottom" as const, other: "top" as const, across: true },
        ];
        const seam = directions.find(({ f, s, across }) => {
          const gap = across ? s.top - f.bottom : s.left - f.right;
          const overlap = across ? Math.min(f.right, s.right) - Math.max(f.left, s.left) : Math.min(f.bottom, s.bottom) - Math.max(f.top, s.top);
          return gap >= -0.5 && gap <= 3 && overlap >= 160;
        });
        if (!seam) continue;
        if (gridPeers.length) {
          const aBox = a.getBoundingClientRect();
          const bBox = b.getBoundingClientRect();
          const column = aBox.width >= bBox.width ? aBox : bBox;
          const matchesColumn = (r: DOMRect) => Math.abs(r.width - column.width) <= 1 && Math.abs(r.height - column.height) <= 1;
          const isGutter = (r: DOMRect) => r.width < column.width / 2 && Math.abs(r.height - column.height) <= 1;
          const columns = gridPeers.filter(matchesColumn).length;
          const gutter = gridPeers.some(isGutter);
          const gutterPair = (a.matches('[aria-hidden="true"]') && isGutter(aBox) && matchesColumn(bBox))
            || (b.matches('[aria-hidden="true"]') && isGutter(bBox) && matchesColumn(aBox));
          if (columns >= 3 && gutter && ((matchesColumn(aBox) && matchesColumn(bBox)) || gutterPair)) continue;
        }
        const { first, second, f, s, side, other, across } = seam;
        const at = across ? f.bottom : f.right;
        const from = across ? Math.max(f.left, s.left) : Math.max(f.top, s.top);
        const to = across ? Math.min(f.right, s.right) : Math.min(f.bottom, s.bottom);
        const gap = across ? s.top - f.bottom : s.left - f.right;
        const separator = lines.some((line) => line.across === across && line.el.parentElement === parent
          && line.el !== first && line.el !== second && line.near >= at - 1 && line.far <= at + gap + 1
          && Math.min(line.to, to) - Math.max(line.from, from) >= 160);
        const samples = [0.25, 0.5, 0.75].flatMap((share) => {
          const along = from + (to - from) * share;
          const [fx, fy] = across ? [along, at - 2] : [at - 2, along];
          const [sx, sy] = across ? [along, at + gap + 2] : [at + gap + 2, along];
          const firstHit = document.elementFromPoint(fx, fy);
          const secondHit = document.elementFromPoint(sx, sy);
          if (!firstHit || !secondHit || !first.contains(firstHit) || !second.contains(secondHit)
            || optedOut(firstHit, "pane-edge") || optedOut(secondHit, "pane-edge")) return [];
          return [{ firstHit, secondHit, firstSurface: surfaceOf(firstHit), secondSurface: surfaceOf(secondHit) }];
        });
        if (samples.length < 2) continue;
        const ownsSurface = (hit: Element, pane: Element) => {
          const box = pane.getBoundingClientRect();
          for (let node: Element | null = hit; node && pane.contains(node); node = node.parentElement) {
            const r = node.getBoundingClientRect();
            const fills = r.left <= box.left + 1 && r.right >= box.right - 1
              && r.top <= box.top + 1 && r.bottom >= box.bottom - 1;
            if (fills && (rgba(getComputedStyle(node).backgroundColor)[3] > 0 || frameOf(node) !== null)) return true;
            if (node === pane) break;
          }
          return false;
        };
        const flexiblePanes = /flex/.test(ps.display) && ps.flexDirection.startsWith("column")
          && [first, second].every((pane) => Number(getComputedStyle(pane).flexGrow) > 0);
        const complementaryPane = [first, second].some((pane) => pane.matches("aside, [role=complementary]"));
        if (across && !flexiblePanes && !complementaryPane && !samples.some(({ firstHit, secondHit }) =>
          ownsSurface(firstHit, first) && ownsSurface(secondHit, second))) continue;
        const borderAt = (hit: Element, pane: Element, edge: number, borderSide: typeof side | typeof other, surface: number[] | null) => {
          if (!surface) return false;
          for (let node: Element | null = hit; node && pane.contains(node); node = node.parentElement) {
            const r = drawnRect(node)!;
            const onEdge = borderSide === "right" ? r.right : borderSide === "left" ? r.left : borderSide === "bottom" ? r.bottom : r.top;
            const length = across ? Math.min(r.right, to) - Math.max(r.left, from) : Math.min(r.bottom, to) - Math.max(r.top, from);
            if (Math.abs(onEdge - edge) <= 1 && length >= 160 && visibleEdge(node, borderSide, surface)) return true;
            if (node === pane) break;
          }
          return false;
        };
        const line = separator || samples.some(({ firstHit, secondHit, firstSurface, secondSurface }) =>
          borderAt(firstHit, first, at, side, firstSurface) || borderAt(secondHit, second, at + gap, other, secondSurface));
        const sameSurface = samples.filter(({ firstSurface, secondSurface }) =>
          firstSurface && secondSurface && colourDistance(firstSurface, secondSurface) <= 12).length >= 2;
        const notch = !line && !sameSurface && gap <= 0.5 && (() => {
          const count = Math.min(80, Math.ceil((to - from) / 8));
          let run = 0;
          for (let index = 0; index < count; index++) {
            const along = from + (to - from) * (index + 0.5) / count;
            const changed = [
              { pane: first, near: at - 2, deep: at - 16 },
              { pane: second, near: at + gap + 2, deep: at + gap + 16 },
            ].some(({ pane, near, deep }) => {
              const edgeHit = across ? document.elementFromPoint(along, near) : document.elementFromPoint(near, along);
              const innerHit = across ? document.elementFromPoint(along, deep) : document.elementFromPoint(deep, along);
              if (!edgeHit || !innerHit || !pane.contains(edgeHit) || !pane.contains(innerHit)
                || optedOut(edgeHit, "pane-edge") || optedOut(innerHit, "pane-edge")) return false;
              const control = innerHit.closest("button, input, select, textarea, [role=button], [role=textbox], [contenteditable=true]");
              if (control && pane.contains(control)) return false;
              for (let frame: Element | null = innerHit; frame && frame !== pane; frame = frame.parentElement) {
                if (!frame.querySelector("h1, h2, h3, h4, h5, h6, [role=heading]")
                  && filledByEditor(frame, [...frame.querySelectorAll(editorSelector)].filter((el) => visibleSet.has(el)))) return false;
              }
              const [edgeSurface, innerSurface] = [surfaceOf(edgeHit), surfaceOf(innerHit)];
              return edgeSurface !== null && innerSurface !== null && colourDistance(edgeSurface, innerSurface) > 12;
            });
            run = changed ? run + 1 : 0;
            if (run >= 2) return true;
          }
          return false;
        })();
        if (!line && (gap > 0.5 || (!sameSurface && !notch))) continue;
        const detail = line
          ? "large panes are split by a drawn line: remove the border and use a step between theme surface tokens"
          : notch
            ? "a pane's surface changes at its edge: keep a consistent step between theme surface tokens, without a border"
            : "large panes share the same surface: use a step between theme surface tokens, without a border";
        issues.push({ ref: ref(second), rule: "pane-edge", element: `${describe(first)} and ${describe(second)}`, detail });
      }
    }
  }

  // count-badge: a count on a small filled pill laid over something (a bell, an avatar, a tab): clipped by a box around
  // it, off-centre on its numerals as the eye reads them (their ink, not their line box), or set at another offset from
  // its icon than the page's other count badges on icons of that size.
  const badges = visible.filter((el) => {
    const s = getComputedStyle(el);
    const r = el.getBoundingClientRect();
    return /absolute|fixed/.test(s.position) && /^\d{1,3}\+?$/.test(el.textContent!.trim()) && r.height <= 28 && r.width <= 56 && rgba(s.backgroundColor)[3] >= 0.5 && !optedOut(el, "count-badge");
  });
  const offsets: { el: Element; icon: number; across: number; down: number }[] = [];
  for (const badge of badges) {
    const b = badge.getBoundingClientRect();
    const d = drawnRect(badge)!;
    const s = getComputedStyle(badge);
    const found = (detail: string) => issues.push({ ref: ref(badge), rule: "count-badge", element: `${describe(badge)}${quoted(badge)}`, detail });
    if (d.width < b.width - 0.5 || d.height < b.height - 0.5) {
      found(`clipped: ${Math.max(0, Math.round(d.width))}×${Math.max(0, Math.round(d.height))} of its ${Math.round(b.width)}×${Math.round(b.height)} is drawn; let it overflow the box around it, or move it inside`);
      continue;
    }
    // The numerals' ink: a run of text is drawn from its font's ascent above the baseline, and the glyphs' own bounds
    // say how far above and below the baseline their ink reaches. Across, the run's advance stands for its ink. The
    // ascent is read at the badge's size, as its line was laid out; the glyphs' bounds at 100px, scaled back, since a
    // Linux host rounds them to whole pixels at a badge's size, which read a centred count as exactly centred in WebKit
    // and 1px high in Chromium.
    const text = document.createTreeWalker(badge, NodeFilter.SHOW_TEXT, { acceptNode: (n) => (n.textContent!.trim() ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_SKIP) }).nextNode() as Text;
    const ts = getComputedStyle(text.parentElement!);
    const range = document.createRange();
    range.selectNodeContents(text);
    const t = range.getBoundingClientRect();
    context.font = `${ts.fontStyle} ${ts.fontWeight} ${ts.fontSize} ${ts.fontFamily}`;
    const ascent = context.measureText(text.textContent!.trim()).fontBoundingBoxAscent;
    context.font = `${ts.fontStyle} ${ts.fontWeight} 100px ${ts.fontFamily}`;
    const glyphs = context.measureText(text.textContent!.trim());
    // Boxes are read as drawn, and a scaled thumbnail draws everything smaller: lengths from styles are scaled to match.
    const scale = b.height / (badge as HTMLElement).offsetHeight;
    const ink = t.top + (ascent + ((glyphs.actualBoundingBoxDescent - glyphs.actualBoundingBoxAscent) * px(ts.fontSize)) / 200) * scale;
    const dy = (ink - b.top) / scale - (px(s.borderTopWidth) + badge.clientHeight / 2);
    const dx = (t.left + t.width / 2 - b.left) / scale - (px(s.borderLeftWidth) + badge.clientWidth / 2);
    // A count already centred on its cap height (text-box-trim) has a trimmed line box this reading can't place, so it
    // is left to its author.
    const trimmed = (ts as CSSStyleDeclaration & { textBoxTrim?: string }).textBoxTrim;
    const way = trimmed && trimmed !== "none" ? [] : [Math.abs(dy) > badgeSlackPx ? `${Math.abs(dy).toFixed(1)}px ${dy < 0 ? "high" : "low"}` : "", Math.abs(dx) > badgeSlackPx ? `${Math.abs(dx).toFixed(1)}px to the ${dx < 0 ? "left" : "right"}` : ""];
    if (way.some(Boolean)) found(`its numerals sit ${way.filter(Boolean).join(" and ")} of the badge's middle: centre their ink, not their line box`);
    // Its icon: a picture beside it in the box it is laid over. A badge is placed by its outer edges, so the offset is
    // from the icon's edge on the badge's side to the badge's edge beyond it, and from top to top: a wider count keeps
    // its place, and a badge on the start corner in right-to-left reads the same as one on the end corner.
    const icon = [...badge.parentElement!.querySelectorAll("svg, img, [role=img]")].find((el) => !badge.contains(el) && !el.parentElement!.closest("svg") && shown(el));
    if (!icon) continue;
    const i = icon.getBoundingClientRect();
    const after = b.left + b.width / 2 > i.left + i.width / 2;
    offsets.push({ el: badge, icon: Math.round(i.width), across: after ? b.right - i.right : i.left - b.left, down: b.top - i.top });
  }
  // The page's usual offset, for an icon's size, is the one most of its badges there share; a badge off it is the odd one.
  type Offset = (typeof offsets)[number];
  const alike = (p: Offset, q: Offset) => Math.abs(p.across - q.across) <= 1 && Math.abs(p.down - q.down) <= 1;
  for (const o of offsets) {
    const peers = offsets.filter((p) => p.icon === o.icon);
    const usual = peers.map((p) => ({ p, n: peers.filter((q) => alike(p, q)).length })).sort((x, y) => y.n - x.n)[0]!.p;
    if (alike(usual, o)) continue;
    issues.push({ ref: ref(o.el), rule: "count-badge", element: `${describe(o.el)}${quoted(o.el)}`, detail: `set ${Math.round(o.across)}px past its ${o.icon}px icon's side and ${Math.round(-o.down)}px above its top, where the page's other badges sit ${Math.round(usual.across)}px and ${Math.round(-usual.down)}px: give every badge one offset` });
  }

  // off-centre-text: one line of words in a control (a button, a tab, a field, its placeholder) drawn off the control's
  // middle, read by its cap height (the middle of a capital, which is what the eye centres), not its line box. A field
  // or an editor tall enough for two lines is a writing area whose text starts at its top, and is left alone.
  const controls = "button, [role=button], [role=tab], input:not([type=checkbox], [type=radio], [type=range], [type=color], [type=file], [type=hidden], [type=image]), textarea, [contenteditable=''], [contenteditable=true]";
  for (const el of visible.filter((el) => el.matches(controls) && !optedOut(el, "off-centre-text"))) {
    const s = getComputedStyle(el);
    const b = el.getBoundingClientRect();
    const field = el.matches("input, textarea");
    // A field draws its value, or else its placeholder in the placeholder's own font; an empty editor, the placeholder
    // its ::before draws; a button or an editor with words, its text.
    const before = getComputedStyle(el, "::before");
    const editor = el.matches("[contenteditable]") && !el.textContent!.trim();
    const value = field ? (el as HTMLInputElement).value || (el as HTMLInputElement).placeholder : editor && /^".+"$/.test(before.content) ? (JSON.parse(before.content) as string) : "";
    const placeholder = field ? !(el as HTMLInputElement).value : Boolean(value);
    const fs = field && placeholder ? getComputedStyle(el, "::placeholder") : placeholder ? before : s;
    context.font = `${fs.fontStyle} ${fs.fontWeight} ${fs.fontSize} ${fs.fontFamily}`;
    let cap = context.measureText("H").actualBoundingBoxAscent;
    const m = context.measureText(value || "H");
    const lineHeight = s.lineHeight === "normal" ? m.fontBoundingBoxAscent + m.fontBoundingBoxDescent : px(s.lineHeight);
    // Boxes are read as drawn, and a scaled thumbnail draws everything smaller: lengths from styles are scaled to match.
    const scale = b.height / (el as HTMLElement).offsetHeight;
    const top = b.top + px(s.borderTopWidth) * scale;
    const contentTop = top + px(s.paddingTop) * scale;
    const contentHeight = el.clientHeight - px(s.paddingTop) - px(s.paddingBottom);
    // A box with room for two lines or more lays its words out from its top (a writing area, an event in a calendar,
    // an icon over its label), so only a box of one line is judged.
    if (b.height > 72 * scale || contentHeight >= lineHeight * 2) continue;
    let baseline: number;
    if (field || !el.textContent!.trim()) {
      if (!value) continue;
      // An input centres its line in its content box; a textarea or an editor starts it at the top.
      baseline = el.matches("input")
        ? contentTop + (contentHeight / 2 + (m.fontBoundingBoxAscent - m.fontBoundingBoxDescent) / 2) * scale
        : contentTop + ((lineHeight - m.fontBoundingBoxAscent - m.fontBoundingBoxDescent) / 2 + m.fontBoundingBoxAscent) * scale;
    } else {
      // Words a person sees: not a screen reader's copy in a 1px box, nor a hidden or see-through one.
      const seenWords = (n: Node) => {
        const box = n.parentElement!.getBoundingClientRect();
        return n.textContent!.trim() && box.width > 1 && box.height > 1 && n.parentElement!.checkVisibility({ opacityProperty: true, visibilityProperty: true });
      };
      const words = document.createTreeWalker(el, NodeFilter.SHOW_TEXT, { acceptNode: (n) => (seenWords(n) ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_SKIP) });
      const seen: Text[] = [];
      for (let n = words.nextNode() as Text | null; n; n = words.nextNode() as Text | null) seen.push(n);
      // A badge laid over an icon (a count at an icon's corner) is positioned out of the line, not the control's words: when
      // the control has words in the line, only those are judged.
      const laid = (n: Text) => { for (let a = n.parentElement; a && a !== el; a = a.parentElement) if (/^(absolute|fixed)$/.test(getComputedStyle(a).position)) return true; return false; };
      const inLine = seen.filter((n) => !laid(n));
      // An icon-only control's badge is no line of words at all.
      if (!inLine.length && el.querySelector("svg, img")) continue;
      const rects: DOMRect[] = [];
      let first: Text | null = null;
      for (const n of inLine.length ? inLine : seen) {
        first ??= n;
        const range = document.createRange();
        range.selectNodeContents(n);
        rects.push(...range.getClientRects());
      }
      if (!first) continue;
      const ts = getComputedStyle(first.parentElement!);
      // Words on more than one line are left alone.
      if (rects.some((r) => Math.abs(r.top - rects[0]!.top) > 2)) continue;
      // An icon above or below the words, as a rail's item draws them, makes a stack whose middle isn't the words'.
      const line = rects[0]!;
      const stacked = [...el.querySelectorAll("svg, img, canvas, video")].some((icon) => {
        const r = icon.getBoundingClientRect();
        return r.width > 1 && r.height > 1 && (r.bottom <= line.top + 1 || r.top >= line.bottom - 1);
      });
      if (stacked) continue;
      context.font = `${ts.fontStyle} ${ts.fontWeight} ${ts.fontSize} ${ts.fontFamily}`;
      // capLabel's text-box-trim already cuts the line box to [cap-top, alphabetic baseline]: that box's own edges
      // are the reading, not a canvas-measured ascent stacked back onto a box already cut to the cap.
      const trimmed = (ts as CSSStyleDeclaration & { textBoxTrim?: string }).textBoxTrim;
      if (trimmed && trimmed !== "none") {
        baseline = line.bottom;
        cap = (line.bottom - line.top) / scale;
      } else {
        baseline = line.top + context.measureText(first.textContent!).fontBoundingBoxAscent * scale;
      }
    }
    // A field with no frame or fill of its own, such as a composer's text area, is centred in the frame around it.
    const frame = !el.matches("input, textarea, [contenteditable]") || filled(el) ? el : [el.parentElement, el.parentElement?.parentElement, el.parentElement?.parentElement?.parentElement].find((a) => a && filled(a) && a.getBoundingClientRect().height <= 72 * scale) ?? el;
    const f = frame.getBoundingClientRect();
    const middle = f.top + (px(getComputedStyle(frame).borderTopWidth) + frame.clientHeight / 2) * scale;
    const dy = (baseline - (cap / 2) * scale - middle) / scale;
    if (Math.abs(dy) > (field || editor ? fieldSlackPx : textSlackPx)) {
      issues.push({ ref: ref(el), rule: "off-centre-text", element: `${describe(el)}${quoted(el)}`, detail: `its ${placeholder ? "placeholder" : "text"} sits ${Math.abs(dy).toFixed(1)}px ${dy < 0 ? "high" : "low"}, by its cap height: even the padding above and below it, and centre it on its cap height, not its line box` });
    }
  }

  // off-centre-ink: a control that holds a thing other than words (an icon, a picture, or a typed glyph such as "…", "·"
  // or "+") whose ink sits off the control's middle, across or down. Ink, not boxes: an icon by what its drawing covers,
  // a glyph by where its strokes fall, so a typed "…" resting on its baseline reads as low. Words are off-centre-text's,
  // and emoji, whose ink the canvas can't read, are left alone. A count or a dot laid over the control is its own thing.
  for (const el of visible.filter((el) => el.matches("button, [role=button], [role=tab]") && !optedOut(el, "off-centre-ink"))) {
    const b = el.getBoundingClientRect();
    const scale = b.height / (el as HTMLElement).offsetHeight;
    if (b.width <= 1 || b.height <= 1 || b.height > 72 * scale) continue;
    const inFlow = (n: Element) => {
      for (let a: Element | null = n; a && a !== el; a = a.parentElement) if (/^(absolute|fixed)$/.test(getComputedStyle(a).position)) return false;
      return true;
    };
    const drawn = (n: Element) => {
      const r = n.getBoundingClientRect();
      return r.width > 1 && r.height > 1 && n.checkVisibility({ opacityProperty: true, visibilityProperty: true }) && inFlow(n);
    };
    let ink: { left: number; top: number; right: number; bottom: number } | null = null;
    const add = (left: number, top: number, right: number, bottom: number) => {
      ink = ink ? { left: Math.min(ink.left, left), top: Math.min(ink.top, top), right: Math.max(ink.right, right), bottom: Math.max(ink.bottom, bottom) } : { left, top, right, bottom };
    };
    let hasWords = false;
    const glyphs = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
    for (let n = glyphs.nextNode() as Text | null; n && !hasWords; n = glyphs.nextNode() as Text | null) {
      const text = n.textContent!.trim();
      if (!text || !drawn(n.parentElement!)) continue;
      if (/[\p{L}\p{N}\p{Extended_Pictographic}]/u.test(text)) hasWords = true;
      else {
        const range = document.createRange();
        const start = n.textContent!.indexOf(text);
        range.setStart(n, start);
        range.setEnd(n, start + text.length);
        const line = range.getBoundingClientRect();
        const ts = getComputedStyle(n.parentElement!);
        context.font = `${ts.fontStyle} ${ts.fontWeight} ${ts.fontSize} ${ts.fontFamily}`;
        const m = context.measureText(text);
        const baseline = line.top + m.fontBoundingBoxAscent * scale;
        add(line.left - m.actualBoundingBoxLeft * scale, baseline - m.actualBoundingBoxAscent * scale, line.left + m.actualBoundingBoxRight * scale, baseline + m.actualBoundingBoxDescent * scale);
      }
    }
    if (!hasWords) {
      hasWords = [el, ...el.querySelectorAll("*")].some((n) => drawn(n) && ["::before", "::after"].some((pseudo) => {
        const style = getComputedStyle(n, pseudo);
        if (style.display === "none" || style.visibility !== "visible" || Number(style.opacity) <= 0
          || /^(absolute|fixed)$/.test(style.position)) return false;
        const content = style.content.match(/^(?:"(?:[^"\\]|\\.)*"\s*)+/)?.[0];
        if (!content) return false;
        // Computed content is CSS text; a slash's alternative label is not painted.
        const text = content.replace(/\\([0-9a-f]{1,6})\s?|\\(.)/gi, (_escape, hex: string | undefined, char: string | undefined) => {
          return hex ? String.fromCodePoint(Number.parseInt(hex, 16)) : char!;
        });
        return /[\p{L}\p{N}\p{Extended_Pictographic}]/u.test(text);
      }));
    }
    if (hasWords) continue;
    for (const svg of el.querySelectorAll("svg")) {
      if (svg.parentElement?.closest("svg") || !drawn(svg)) continue;
      const box = svg.getBBox();
      const ctm = svg.getScreenCTM();
      if (!ctm || (!box.width && !box.height)) continue;
      const corners = [[box.x, box.y], [box.x + box.width, box.y], [box.x, box.y + box.height], [box.x + box.width, box.y + box.height]].map(([x, y]) => new DOMPoint(x, y).matrixTransform(ctm));
      add(Math.min(...corners.map((p) => p.x)), Math.min(...corners.map((p) => p.y)), Math.max(...corners.map((p) => p.x)), Math.max(...corners.map((p) => p.y)));
    }
    for (const media of el.querySelectorAll("img, canvas, video")) {
      if (!drawn(media)) continue;
      const r = media.getBoundingClientRect();
      add(r.left, r.top, r.right, r.bottom);
    }
    const found = ink as { left: number; top: number; right: number; bottom: number } | null;
    if (!found) continue;
    const s = getComputedStyle(el);
    const middleX = b.left + (px(s.borderLeftWidth) + (el as HTMLElement).clientWidth / 2) * scale;
    const middleY = b.top + (px(s.borderTopWidth) + (el as HTMLElement).clientHeight / 2) * scale;
    const dx = ((found.left + found.right) / 2 - middleX) / scale;
    const dy = ((found.top + found.bottom) / 2 - middleY) / scale;
    const off = [Math.abs(dy) > inkSlackPx ? `${Math.abs(dy).toFixed(1)}px ${dy < 0 ? "high" : "low"}` : "", Math.abs(dx) > inkSlackPx ? `${Math.abs(dx).toFixed(1)}px to the ${dx < 0 ? "left" : "right"}` : ""].filter(Boolean);
    if (off.length) {
      issues.push({ ref: ref(el), rule: "off-centre-ink", element: `${describe(el)}${quoted(el)}`, detail: `its ink sits ${off.join(" and ")} of its middle: centre what it draws, not its box, and draw a more or overflow control as an icon, never a typed "…", which rests on the text's baseline` });
    }
  }

  // type-scale and shadow-scale: what the page draws, counted once. Text an element opts out of with a reason (hand
  // lettering, say) is art, so it is left out of the size and weight counts; the rest of the page is still counted.
  const texts = visible.filter((el) => hasText(el) && !optedOut(el, "type-scale"));
  const count = <T,>(values: T[]) => {
    const seen = new Map<T, number>();
    for (const v of values) seen.set(v, (seen.get(v) ?? 0) + 1);
    return seen;
  };
  const sizes = count(texts.map((el) => Math.round(px(getComputedStyle(el).fontSize) * 2) / 2));
  // Weights are counted within a text role: headings keep their own weight, so a semibold heading leaves the running
  // text its regular, medium and bold, as Refactoring UI's two or three weights for UI text intend.
  const isHeading = (el: Element) => el.closest("h1, h2, h3, h4, h5, h6, [role='heading']") !== null;
  const weightsOf = (heading: boolean) => count(texts.filter((el) => isHeading(el) === heading).map((el) => Number(getComputedStyle(el).fontWeight)));
  const rarest = <T,>(seen: Map<T, number>, of: (el: Element) => T) => texts.find((el) => of(el) === [...seen].sort((a, b) => a[1] - b[1])[0]![0])!;
  if (sizes.size > maxSizes) {
    const list = [...sizes.keys()].sort((a, b) => a - b);
    issues.push({ ref: ref(rarest(sizes, (el) => Math.round(px(getComputedStyle(el).fontSize) * 2) / 2)), rule: "type-scale", element: "the page's text sizes", detail: `${list.length} sizes (${list.join(", ")} px); a type scale holds ${maxSizes} or fewer` });
  }
  for (const heading of [false, true]) {
    const weights = weightsOf(heading);
    if (weights.size <= maxWeights) continue;
    const list = [...weights.keys()].sort((a, b) => a - b);
    const role = (el: Element) => isHeading(el) === heading;
    const rarestWeight = [...weights].sort((a, b) => a[1] - b[1])[0]![0];
    issues.push({ ref: ref(texts.find((el) => role(el) && Number(getComputedStyle(el).fontWeight) === rarestWeight)!), rule: "type-scale", element: heading ? "the page's heading weights" : "the page's font weights", detail: `${list.length} weights (${list.join(", ")}); keep to ${maxWeights}` });
  }
  // giant-text: the size that carries most of the page's running text, counted by its own characters, outside headings.
  // A page with little running text (a splash, a sign-in) has no reading size to judge. Emoji count for nothing: they are
  // pictures set in a font, and a picker draws its grid of them large on purpose.
  const emoji = /\p{Extended_Pictographic}|\p{Emoji_Modifier}|\p{Regional_Indicator}|\u200d|\ufe0f|\u20e3/gu;
  const reading = new Map<number, { chars: number; first: Element }>();
  for (const el of texts) {
    if (isHeading(el) || optedOut(el, "giant-text")) continue;
    const chars = [...el.childNodes].reduce((n, node) => n + (node.nodeType === 3 ? node.textContent!.replace(emoji, "").trim().length : 0), 0);
    const size = Math.round(px(getComputedStyle(el).fontSize) * 2) / 2;
    const seen = reading.get(size);
    if (seen) seen.chars += chars;
    else reading.set(size, { chars, first: el });
  }
  const [main] = [...reading].sort((a, b) => b[1].chars - a[1].chars);
  if (main && main[1].chars >= 120 && main[0] > readingPx) {
    issues.push({ ref: ref(main[1].first), rule: "giant-text", element: "the page's running text", detail: `most of it is drawn at ${main[0]}px (${main[1].chars} characters); keep reading text to ${readingPx}px or under at every screen size` });
  }

  const shadowed = visible.filter((el) => getComputedStyle(el).boxShadow !== "none" && frameOf(el) === null);
  const shadows = count(shadowed.map((el) => getComputedStyle(el).boxShadow));
  if (shadows.size > maxShadows && !optedOut(document.body, "shadow-scale")) {
    const rare = [...shadows].sort((a, b) => a[1] - b[1])[0]![0];
    issues.push({ ref: ref(shadowed.find((el) => getComputedStyle(el).boxShadow === rare)!), rule: "shadow-scale", element: "the page's shadows", detail: `${shadows.size} different shadows; an elevation scale holds ${maxShadows} or fewer` });
  }

  // grey-on-colour: a neutral grey on a saturated fill.
  for (const el of texts) {
    if (optedOut(el, "grey-on-colour")) continue;
    const fg = rgba(getComputedStyle(el).color);
    const bg = backgroundOf(el);
    if (!bg) continue;
    const [f, b] = [hsl(fg), hsl(bg)];
    if (f.s < 0.12 && f.l > 0.3 && f.l < 0.75 && b.s >= 0.35 && b.l > 0.15 && b.l < 0.85) {
      issues.push({ ref: ref(el), rule: "grey-on-colour", element: `${describe(el)}${quoted(el)}`, detail: `grey text (rgb ${fg.slice(0, 3).join(" ")}) on a coloured background (rgb ${bg.slice(0, 3).join(" ")}): use a shade of the background's hue` });
    }
  }

  // heading-hierarchy: each heading against the nearest heading above it of a higher rank.
  const drawnSize = (heading: Element) => Math.max(...[heading, ...heading.querySelectorAll("*")].filter((el) => el === heading || (hasText(el) && shown(el))).map((el) => px(getComputedStyle(el).fontSize)));
  for (const [at, heading] of headings.entries()) {
    const level = headingLevel(heading);
    const above = headings.slice(0, at).reverse().find((h) => headingLevel(h) < level);
    if (!above || optedOut(heading, "heading-hierarchy")) continue;
    const [mine, theirs] = [drawnSize(heading), drawnSize(above)];
    if (mine > theirs + 1) {
      issues.push({
        ref: ref(heading),
        rule: "heading-hierarchy",
        element: `${describe(heading)}${quoted(heading)}`,
        detail: `${Math.round(mine)}px, larger than the ${describe(above)}${quoted(above)} it sits under at ${Math.round(theirs)}px`,
      });
    }
  }

  // person-shape: a person's picture, a presence dot, an agent's mark and a group's "+N" chip each take the avatar's standard squircle, read from the
  // computed radius against the shorter side (a circle is a half; the avatar's squircle is 0.44 for a person and 0.24 for a team or an agent).
  for (const el of document.querySelectorAll<HTMLElement>("[data-ouro-avatar-surface], [data-ouro-avatar-presence], [data-ouro-avatar-agent], [data-ouro-avatar-more], [data-ouro-person-shape]")) {
    const box = el.getBoundingClientRect();
    if (box.width <= 0 || box.height <= 0 || !el.checkVisibility({ visibilityProperty: true }) || optedOut(el, "person-shape")) continue;
    // A presence dot the Avatar draws as its own squircle path has no radius to measure.
    if (el.hasAttribute("data-ouro-avatar-presence") && el.querySelector("[data-ouro-presence-shape]") !== null) continue;
    const owner = el.closest<HTMLElement>('[data-ouro="avatar"]');
    const team = owner !== null && ["square", "agent"].includes(owner.dataset["shape"] ?? "") && el.hasAttribute("data-ouro-avatar-surface");
    const wanted = team ? 0.24 : 0.44;
    const s = getComputedStyle(el);
    const side = Math.min(box.width, box.height);
    const ratio = Math.max(...[s.borderTopLeftRadius, s.borderTopRightRadius, s.borderBottomRightRadius, s.borderBottomLeftRadius].map((value) => (value.endsWith("%") ? parseFloat(value) / 100 : px(value) / side)));
    if (Math.abs(ratio - wanted) <= 0.03) continue;
    const what = ratio >= 0.49 ? "a circle" : `a radius of ${(ratio * 100).toFixed(0)}% of its side`;
    issues.push({ ref: ref(el), rule: "person-shape", element: `${describe(el)}${quoted(el)}`, detail: `${what} where the avatar's squircle is ${(wanted * 100).toFixed(0)}%: take the Avatar component's corner shape (rounded-[${(wanted * 100).toFixed(0)}%] with corner-shape: squircle), not rounded-full or a radius of its own` });
  }

  // squircle-missing: only where the engine can't draw corner-shape itself.
  for (const el of cornerShape ? [] : visible) {
    const s = getComputedStyle(el);
    const box = el.getBoundingClientRect();
    const half = Math.min(box.width, box.height) / 2;
    const radius = Math.max(...([s.borderTopLeftRadius, s.borderTopRightRadius, s.borderBottomRightRadius, s.borderBottomLeftRadius]).map((value) => {
      return value.endsWith("%") ? (parseFloat(value) / 100) * 2 * half : px(value);
    }));
    if (radius < squirclePx || radius >= half - 0.5 || s.clipPath !== "none" || optedOut(el, "squircle-missing") || !filled(el)) continue;
    issues.push({ ref: ref(el), rule: "squircle-missing", element: `${describe(el)}${quoted(el)}`, detail: `${Math.round(radius)}px plain circular radius on a ${Math.round(box.width)}x${Math.round(box.height)} surface, in an engine without corner-shape: add squircleCorners() to your build's PostCSS plugins, or clip the surface to a squircle with clip-path` });
  }
  return issues;
}

// baked-corner, first half: the pictures and videos worth reading, with how round their drawn corners are (their own
// radius, or a clipping box's that they fill).
function listCornerMedia(limit = 12): CornerMedia[] {
  const counter = window as unknown as { __ouroCheckRef?: number };
  const found: CornerMedia[] = [];
  for (const el of document.querySelectorAll("img, video, canvas")) {
    if (found.length >= limit) break;
    const r = el.getBoundingClientRect();
    if (r.width < 96 || r.height < 96 || el.closest("[hidden], [aria-hidden=true]")) continue;
    let allowed = false;
    for (let n: Element | null = el; n; n = n.parentElement) {
      const rules = (n.getAttribute("data-ouro-allow") ?? "").split(/\s+/);
      if ((rules.includes("baked-corner") || rules.includes("all")) && (n.getAttribute("data-ouro-allow-why") ?? "").trim()) allowed = true;
    }
    const s = getComputedStyle(el);
    if (allowed || s.visibility === "hidden" || Number(s.opacity) <= 0.05) continue;
    // The roundest clipping box the media fills: its frame, however far up it is; and the first fill behind that.
    let radius = parseFloat(s.borderTopLeftRadius) || 0;
    let frame: Element = el;
    for (let n = el.parentElement; n && n !== document.body; n = n.parentElement) {
      const box = n.getBoundingClientRect();
      // A wrapper that draws no box of its own (display: contents, as a picture element often is) is passed over.
      if (!box.width || !box.height) continue;
      if (Math.abs(box.left - r.left) > 2 || Math.abs(box.top - r.top) > 2 || Math.abs(box.width - r.width) > 4) break;
      const ns = getComputedStyle(n);
      if (/hidden|clip/.test(ns.overflow) && (parseFloat(ns.borderTopLeftRadius) || 0) > radius) [radius, frame] = [parseFloat(ns.borderTopLeftRadius), n];
    }
    const context = document.createElement("canvas").getContext("2d", { willReadFrequently: true })!;
    // A CSS colour as RGB, or null when it is mostly transparent.
    const rgb = (colour: string) => {
      context.clearRect(0, 0, 1, 1);
      context.fillStyle = colour;
      context.fillRect(0, 0, 1, 1);
      const [red, green, blue, alpha] = context.getImageData(0, 0, 1, 1).data;
      return alpha! >= 128 ? [red!, green!, blue!] : null;
    };
    let behind = [255, 255, 255];
    for (let n = frame.parentElement; n; n = n.parentElement) {
      const fill = rgb(getComputedStyle(n).backgroundColor);
      if (fill) {
        behind = fill;
        break;
      }
    }
    // Never their fills: a dark card behind a recording would hide the recording's dark corners.
    const own = [el, frame].flatMap((n) => {
      const ns = getComputedStyle(n);
      const sides = ["top", "right", "bottom", "left"].filter((side) => parseFloat(ns.getPropertyValue(`border-${side}-width`)) > 0);
      const outline = ns.outlineStyle !== "none" && parseFloat(ns.outlineWidth) > 0 ? [ns.outlineColor] : [];
      return [...sides.map((side) => ns.getPropertyValue(`border-${side}-color`)), ...outline].map(rgb).filter((c): c is number[] => c !== null);
    });
    counter.__ouroCheckRef = (counter.__ouroCheckRef ?? 0) + 1;
    const ref = `c${counter.__ouroCheckRef}`;
    el.setAttribute("data-ouro-check-ref", `${el.getAttribute("data-ouro-check-ref") ?? ""} ${ref}`.trim());
    const src = (el as HTMLImageElement).currentSrc || (el as HTMLImageElement).src || "";
    const name = src && !/^(data|blob):/.test(src) ? new URL(src, location.href).pathname.split("/").filter(Boolean).slice(-2).join("/") : el.tagName.toLowerCase();
    // A round crop (an avatar, a pill) is round on purpose; its corners are the page's.
    if (radius >= Math.min(r.width, r.height) / 4) continue;
    found.push({ ref, element: name, box: { x: r.left + scrollX, y: r.top + scrollY, width: r.width, height: r.height }, radius, behind, own });
  }
  return found;
}

// Waits, up to 3 s each, for a media to draw: a picture decoded, or a video held still on its first frame (loaded first
// when the page waits for a play, as preload="none" does), so every run reads the same pixels; then two frames.
async function mediaDrawn(ref: string): Promise<void> {
  const el = document.querySelector(`[data-ouro-check-ref~="${ref}"]`)!;
  const wait = (event: string) => Promise.race([new Promise((done) => el.addEventListener(event, done, { once: true })), new Promise((done) => setTimeout(done, 3000))]);
  if (el instanceof HTMLVideoElement) {
    if (!el.paused) {
      const paused = wait("pause");
      el.pause();
      await paused;
    }
    if (el.readyState < 2) {
      el.preload = "auto";
      el.load();
      await wait("loadeddata");
    }
    // WebKit can report where playback stopped after a seek has landed, so look again and seek again until it holds.
    for (let tries = 0; el.currentTime !== 0 && tries < 3; tries++) {
      el.currentTime = 0;
      await wait("seeked");
      await new Promise((done) => requestAnimationFrame(done));
    }
  } else if (el instanceof HTMLImageElement) await el.decode().catch(() => undefined);
  await new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done)));
}

// Where a media is on the screen now, as a clip for a picture of it, and the corners the screen shows as the media: each
// hit-tests, a little inside, to the media or to the frame it fills. A corner off the screen, or under a fixed bar or
// another element, is not the media's to judge.
function shownCorners(ref: string): { corners: string[]; clip: { x: number; y: number; width: number; height: number } } {
  const el = document.querySelector(`[data-ouro-check-ref~="${ref}"]`)!;
  const r = el.getBoundingClientRect();
  const [x, y] = [Math.max(0, r.left), Math.max(0, r.top)];
  const clip = { x, y, width: Math.min(r.right, innerWidth) - x, height: Math.min(r.bottom, innerHeight) - y };
  const inset = Math.min(12, r.width / 4, r.height / 4);
  const points: [string, number, number][] = [["top left", r.left + inset, r.top + inset], ["top right", r.right - inset, r.top + inset], ["bottom left", r.left + inset, r.bottom - inset], ["bottom right", r.right - inset, r.bottom - inset]];
  const corners = points
    .filter(([, x, y]) => {
      const hit = document.elementFromPoint(x, y);
      if (!hit) return false;
      const box = hit.getBoundingClientRect();
      return el.contains(hit) || (hit.contains(el) && Math.abs(box.left - r.left) <= 2 && Math.abs(box.top - r.top) <= 2 && Math.abs(box.width - r.width) <= 4);
    })
    .map(([name]) => name);
  return { corners, clip };
}

// baked-corner, second half: reads each corner of the media as drawn, pixel by pixel along its diagonal. A corner drawn
// right shows the colour behind the frame outside its curve, the media's edge colour inside it (where the two edges
// beside the corner agree), and a blend of the two on the curve. A corner is baked in when a band of pixels is none of
// these and the diagonal then turns back to the edges' colour further in: the shape a window's own rounded corner
// makes in a screen recording, drawn inside the page's frame. Two corners must show it in the same colour, so a
// photograph's dark corners aren't one.
async function readCorners(readings: CornerReading[]): Promise<PageIssue[]> {
  const issues: PageIssue[] = [];
  for (const { ref, element, shot, radius, behind: computed, own, corners: shown } of readings) {
    const picture = new Image();
    picture.src = shot;
    await picture.decode();
    const [w, h] = [picture.naturalWidth, picture.naturalHeight];
    const canvas = document.createElement("canvas");
    [canvas.width, canvas.height] = [w, h];
    const context = canvas.getContext("2d", { willReadFrequently: true })!;
    context.drawImage(picture, 0, 0);
    const at = (x: number, y: number) => [...context.getImageData(Math.round(x), Math.round(y), 1, 1).data].slice(0, 3);
    const far = (a: number[], b: number[]) => Math.hypot(a[0]! - b[0]!, a[1]! - b[1]!, a[2]! - b[2]!);
    const edge = Math.min(Math.max(2 * radius + 8, 24), Math.min(w, h) / 3);
    // Each corner as an origin and the directions into the media from it.
    const corners = ([["top left", 0, 0, 1, 1], ["top right", w - 1, 0, -1, 1], ["bottom left", 0, h - 1, 1, -1], ["bottom right", w - 1, h - 1, -1, -1]] as const).filter(([name]) => shown.includes(name));
    // How far a colour is from every blend of two others.
    const offBlend = (k: number[], p: number[], q: number[]) => {
      const pq = [q[0]! - p[0]!, q[1]! - p[1]!, q[2]! - p[2]!];
      const t = Math.max(0, Math.min(1, ((k[0]! - p[0]!) * pq[0]! + (k[1]! - p[1]!) * pq[1]! + (k[2]! - p[2]!) * pq[2]!) / Math.max(1, pq[0]! ** 2 + pq[1]! ** 2 + pq[2]! ** 2)));
      return far(k, [p[0]! + t * pq[0]!, p[1]! + t * pq[1]!, p[2]! + t * pq[2]!]);
    };
    const reach = Math.min(Math.ceil(radius * 1.2) + 4, 40, Math.floor(Math.min(w, h) / 4));
    // The colour of a corner's band, or null when it has none.
    const band = ([, x, y, dx, dy]: (typeof corners)[number]): number[] | null => {
      // What shows behind the frame: the nearest fill in the styles, or the page as drawn at the corner's own tip, outside
      // a curve of 3 px or more, whatever paints it there.
      const tip = radius >= 3 ? at(x, y) : computed;
      let odd: number[] | null = null;
      let flat = 0;
      for (let c = 1; c <= reach; c++) {
        const [k, a, d] = [at(x + dx * c, y + dy * c), at(x + dx * edge, y + dy * c), at(x + dx * c, y + dy * edge)];
        if (far(a, d) >= 40) continue;
        if (odd && far(k, a) < 40 && far(k, d) < 40) {
          if (flat >= 2) return odd;
          odd = null;
        }
        // A baked corner is one flat fill: a colour that wanders along the diagonal, such as a glow in the picture, is content.
        if (odd) {
          if (far(k, odd) < 30) flat++;
          else if (flat < 2) odd = null;
        }
        // A colour the frame or the media draws itself (its border, its fill) is its own frame, not a corner baked in.
        if (!odd && offBlend(k, computed, a) > 80 && offBlend(k, tip, a) > 80 && far(k, d) > 80 && !own.some((c) => offBlend(k, computed, c) < 40)) { odd = k; flat = 0; }
      }
      return null;
    };
    const bands = corners.flatMap((corner) => {
      const colour = band(corner);
      return colour ? [{ name: corner[0], colour }] : [];
    });
    const baked = bands.filter(({ colour }) => bands.some((other) => other.colour !== colour && far(colour, other.colour) < 40));
    if (baked.length >= 2) {
      issues.push({ ref, rule: "baked-corner", element, detail: `the ${baked.map(({ name }) => name).join(", ")} corners draw a colour neither edge beside them has: the media's own corners show inside its frame` });
    }
  }
  return issues;
}
