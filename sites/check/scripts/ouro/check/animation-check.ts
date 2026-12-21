export { findHiddenAnimations };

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
