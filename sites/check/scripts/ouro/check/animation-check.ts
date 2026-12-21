export { findHiddenAnimations, findOffPivot };

import type { PageIssue } from "./size-check.ts";

/**
 * Finds running endless animations whose target is invisible or has no box, including
 * opacity and visibility inherited from ancestors. Runs in the page without a frame sampler.
 * Pause the animation while hidden, then resume it when its content is shown.
 * @claim "Finds running endless animations whose target is invisible or has no box, including opacity and visibility inherited from ancestors." test/check-animation-in-page.test.ts verify:testExists(test/check-animation-in-page.test.ts::hidden-animation > finds invisible running infinite animations, once per target)
 * @internal
 */
function findHiddenAnimations(): PageIssue[] {
  const issues: PageIssue[] = [];
  const seen = new Set<Element>();
  const counter = window as unknown as { __ouroCheckRef?: number };
  const describe = (target: Element): string => {
    const tag = target.tagName.toLowerCase();
    if (target.id) return `${tag}#${CSS.escape(target.id)}`;
    const parent = target.parentElement;
    return parent ? `${describe(parent)} > ${tag}:nth-child(${[...parent.children].indexOf(target) + 1})` : tag;
  };
  for (const animation of document.getAnimations()) {
    const effect = animation.effect;
    if (!(effect instanceof KeyframeEffect) || !effect.target || animation.playState !== "running" || effect.getTiming().iterations !== Infinity) continue;
    const target = effect.target;
    if (seen.has(target)) continue;
    const box = target.getBoundingClientRect();
    if (target.checkVisibility({ visibilityProperty: true, opacityProperty: true }) && box.width > 0 && box.height > 0) continue;
    const allow = target.closest("[data-ouro-allow~=hidden-animation], [data-ouro-allow~=all]");
    if (allow && (allow.getAttribute("data-ouro-allow-why") ?? "").trim()) continue;
    seen.add(target);
    counter.__ouroCheckRef = (counter.__ouroCheckRef ?? 0) + 1;
    const ref = `a${counter.__ouroCheckRef}`;
    target.setAttribute("data-ouro-check-ref", `${target.getAttribute("data-ouro-check-ref") ?? ""} ${ref}`.trim());
    issues.push({
      ref, rule: "hidden-animation",
      element: `${describe(target)}${effect.pseudoElement ?? ""}`,
      detail: "an invisible element has a running endless animation: remove the animation or set animation-play-state: paused while hidden, and resume it when shown",
    });
  }
  return issues;
}

/**
 * Finds running animations that turn an element (`rotate()` in `transform`, or the `rotate` property) about a point
 * off its own centre, so it swings round its pivot instead of spinning in place, as an SVG element does by default:
 * it turns about the drawing's top left corner unless given `transform-box: fill-box; transform-origin: center`.
 * Seeks each animation to four points of one cycle, reads the centre of the element's box at each and puts the time
 * back; a centre that moves more than 2px is a finding. Keyframes that also translate (an orbit) are left alone, and
 * so is an element that turns about its centre inside a parent that moves.
 * @claim "Seeks each animation to four points of one cycle, reads the centre of the element's box at each and puts the time back; a centre that moves more than 2px is a finding." test/check-animation-in-page.test.ts verify:testExists(test/check-animation-in-page.test.ts::off-pivot > finds an SVG group turning about the drawing's corner, and puts its time back)
 * @internal
 */
function findOffPivot(): PageIssue[] {
  const issues: PageIssue[] = [];
  const seen = new Set<Element>();
  const counter = window as unknown as { __ouroCheckRef?: number };
  const describe = (target: Element): string => {
    const tag = target.tagName.toLowerCase();
    if (target.id) return `${tag}#${CSS.escape(target.id)}`;
    const parent = target.parentElement;
    return parent ? `${describe(parent)} > ${tag}:nth-child(${[...parent.children].indexOf(target) + 1})` : tag;
  };
  const has = (value: unknown, pattern: RegExp) => typeof value === "string" && pattern.test(value);
  for (const animation of document.getAnimations()) {
    const effect = animation.effect;
    if (!(effect instanceof KeyframeEffect) || !effect.target || effect.pseudoElement || animation.playState !== "running") continue;
    const frames = effect.getKeyframes();
    const turns = frames.some((frame) => has(frame.transform, /rotate/) || has(frame.rotate, /^(?!none$)/));
    const moves = frames.some((frame) => has(frame.transform, /translate|matrix|perspective/) || has(frame.translate, /^(?!none$)/) || has(frame.offsetPath, /^(?!none$)/));
    const target = effect.target;
    if (!turns || moves || seen.has(target)) continue;
    const allow = target.closest("[data-ouro-allow~=off-pivot], [data-ouro-allow~=all]");
    if (allow && (allow.getAttribute("data-ouro-allow-why") ?? "").trim()) continue;
    const { delay, duration } = effect.getComputedTiming();
    const was = animation.currentTime;
    const centres = [0.125, 0.375, 0.625, 0.875].map((part) => {
      animation.currentTime = Number(delay) + part * Number(duration);
      const box = target.getBoundingClientRect();
      return { x: box.x + box.width / 2, y: box.y + box.height / 2, empty: box.width === 0 && box.height === 0 };
    });
    animation.currentTime = was;
    if (centres.some(({ empty }) => empty)) continue;
    const moved = Math.round(Math.max(...centres.map(({ x, y }) => Math.hypot(x - centres[0]!.x, y - centres[0]!.y))));
    if (moved <= 2) continue;
    seen.add(target);
    counter.__ouroCheckRef = (counter.__ouroCheckRef ?? 0) + 1;
    const ref = `a${counter.__ouroCheckRef}`;
    target.setAttribute("data-ouro-check-ref", `${target.getAttribute("data-ouro-check-ref") ?? ""} ${ref}`.trim());
    const svg = target instanceof SVGElement && target.ownerSVGElement !== null;
    issues.push({
      ref, rule: "off-pivot",
      element: describe(target),
      detail: `it turns about a point off its own centre, which moves ${moved}px as it turns: ${svg ? "an SVG element turns about the drawing's corner unless it has transform-box: fill-box; transform-origin: center" : "set transform-origin: center, or the point it is meant to turn about"}`,
    });
  }
  return issues;
}
