export { collectAccessibleNames, findAccessibleNameIssues, judgeAccessibleNames };
export type { CollectedName };

import { nameFault } from "./ouro-accessible-name.mts";
import type { PageIssue } from "./size-check.ts";

// Accessible-name check (Ouro HX's `name.well-formed` claim, standard/hx/accessible-names.md). `collectAccessibleNames`
// runs in the page (page.evaluate), so nothing in it may close over anything outside its function; `judgeAccessibleNames`
// runs core's vendored rule (`ouro-accessible-name.mts`) over what it collected, so web and the native kits judge every
// name by the same code and conformance cases.
//
//   accessible-name  a visible control or meaningful picture whose accessible name is empty, breaks the line or holds a
//                    control character, holds no letter or number, holds a machine id, or leaves out the words the
//                    control shows (WCAG 2.5.3, Label in Name). Explicitly decorative pictures (`alt=""`, or
//                    `role="presentation"` / `role="none"`) pass.
//
// An element opts out with data-ouro-allow="accessible-name" (or "all") and a reason in data-ouro-allow-why.

interface CollectedName {
  ref: string;
  element: string;
  kind: "control" | "picture";
  name: string;
  visible?: string;
}

function collectAccessibleNames(): CollectedName[] {
  const results: CollectedName[] = [];
  const counter = window as unknown as { __ouroCheckRef?: number };
  const ref = (el: Element) => {
    counter.__ouroCheckRef = (counter.__ouroCheckRef ?? 0) + 1;
    const id = `an${counter.__ouroCheckRef}`;
    el.setAttribute("data-ouro-check-ref", `${el.getAttribute("data-ouro-check-ref") ?? ""} ${id}`.trim());
    return id;
  };
  const optedOut = (el: Element) => {
    for (let n: Element | null = el; n; n = n.parentElement) {
      const rules = (n.getAttribute("data-ouro-allow") ?? "").split(/\s+/);
      if ((rules.includes("accessible-name") || rules.includes("all")) && (n.getAttribute("data-ouro-allow-why") ?? "").trim()) return true;
    }
    return false;
  };
  const roleOf = (el: Element): string => (el.getAttribute("role") ?? "").trim().split(/\s+/)[0]!.toLowerCase();
  const contentRoles = new Set(["button", "link", "checkbox", "radio", "switch", "tab", "menuitem", "menuitemcheckbox", "menuitemradio", "option", "treeitem"]);
  const valueRoles = new Set(["textbox", "searchbox", "combobox", "slider", "spinbutton"]);
  const supportsContentName = (el: Element): boolean => {
    const role = roleOf(el);
    if (role) return contentRoles.has(role);
    return el.tagName === "BUTTON" || el.tagName === "A" || el.tagName === "SUMMARY";
  };
  const isButtonInput = (el: Element): el is HTMLInputElement =>
    el.tagName === "INPUT" && ["button", "submit", "reset"].includes((el as HTMLInputElement).type);

  const visuallyHidden = (el: Element): boolean => {
    const s = getComputedStyle(el);
    if (s.display === "none" || s.visibility === "hidden" || s.visibility === "collapse" || Number(s.opacity) === 0) return true;
    if (s.clip === "rect(0px, 0px, 0px, 0px)" || s.clipPath === "inset(50%)") return true;
    const r = el.getBoundingClientRect();
    return (s.overflow === "hidden" || s.overflow === "clip") && (r.width <= 1 || r.height <= 1);
  };

  const inTree = (el: Element, isPicture: boolean): boolean => {
    if (el.closest('[hidden], [inert], [aria-hidden="true"], template, script, style, noscript, details:not([open]) > :not(summary), [data-base-ui-focus-guard]')) return false;
    const s = getComputedStyle(el);
    if (s.display === "none" || s.visibility === "hidden" || s.visibility === "collapse") return false;
    if (el.getClientRects().length === 0) return false;
    const role = roleOf(el);
    if (isPicture) {
      const r = el.getBoundingClientRect();
      if (r.width === 0 || r.height === 0) return false;
      if (role === "presentation" || role === "none") return false;
      if (el.tagName === "IMG" && el.getAttribute("alt") === "" && !(el.getAttribute("aria-label") ?? "").trim() && !(el.getAttribute("aria-labelledby") ?? "").trim()) return false;
      return true;
    }
    return !((role === "presentation" || role === "none") && (el as HTMLElement).tabIndex < 0);
  };

  const svgTitle = (svg: Element): string => {
    for (const child of svg.children) {
      if (child.tagName.toLowerCase() === "title") return child.textContent!.replace(/[\r\n\t ]+/g, " ").replace(/^ +| +$/g, "");
    }
    return "";
  };

  const textFrom = (root: Element, options: { ignoreHidden: boolean; skipEl?: Element; visibleOnly: boolean }): string => {
    let out = "";
    const append = (chunk: string, separate = false) => {
      if (!chunk) return;
      if (separate && out && !out.endsWith(" ") && !chunk.startsWith(" ")) out += " ";
      out += chunk;
    };
    const walk = (node: Node) => {
      if (node.nodeType === 3) {
        const raw = node.nodeValue!;
        const ws = getComputedStyle(node.parentElement!).whiteSpace;
        append(ws.startsWith("pre") ? raw : raw.replace(/[\r\n\t ]+/g, " "));
        return;
      }
      if (node.nodeType !== 1) return;
      const el = node as Element;
      const tag = el.tagName;
      if (tag === "SCRIPT" || tag === "STYLE" || tag === "NOSCRIPT" || tag === "TEMPLATE") return;
      if (options.skipEl && (el === options.skipEl || el.matches("input, select, textarea"))) return;
      if (options.visibleOnly) {
        if (el.hasAttribute("hidden") || visuallyHidden(el)) return;
        if (tag === "SVG" || tag === "svg" || tag === "KBD") return;
        if (tag === "BR") {
          append(" ");
          return;
        }
      } else {
        if (el.getAttribute("aria-hidden") === "true") return;
        if (el !== root && !options.ignoreHidden) {
          const s = getComputedStyle(el);
          if (el.hasAttribute("hidden") || s.display === "none" || s.visibility === "hidden" || s.visibility === "collapse") return;
        }
        if (tag === "IMG") {
          append(el.getAttribute("alt") ?? "", true);
          return;
        }
        if (tag === "SVG" || tag === "svg") {
          const labelled = el.getAttribute("aria-label") ?? "";
          append(labelled.trim() ? labelled : svgTitle(el), true);
          return;
        }
        if (tag === "BR") {
          append(" ");
          return;
        }
        if (el !== root) {
          const innerLabel = el.getAttribute("aria-label") ?? "";
          if (innerLabel.trim()) {
            append(innerLabel, true);
            return;
          }
        }
      }
      const block = el !== root && !getComputedStyle(el).display.startsWith("inline");
      if (block) append(" ");
      for (const child of el.childNodes) walk(child);
      if (block) append(" ");
    };
    walk(root);
    return out.replace(/^ +| +$/g, "");
  };

  const labelledByTargets = (el: Element): Element[] => {
    const ids = (el.getAttribute("aria-labelledby") ?? "").trim().split(/\s+/).filter(Boolean);
    const targets: Element[] = [];
    const seenIds = new Set<string>();
    for (const id of ids) {
      if (seenIds.has(id)) continue;
      seenIds.add(id);
      const target = document.getElementById(id);
      if (target) targets.push(target);
    }
    return targets;
  };

  const labelledByText = (targets: readonly Element[]): string => {
    const parts: string[] = [];
    for (const target of targets) {
      const aria = target.getAttribute("aria-label") ?? "";
      const text = aria.trim() ? aria : textFrom(target, { ignoreHidden: true, visibleOnly: false });
      if (text.trim()) parts.push(text);
    }
    return parts.join(" ");
  };

  // When a content-named control's aria-labelledby only references its own descendants (e.g. to reorder a decorative
  // avatar after the row's content), every non-hidden visible text node inside those targets already enters the name
  // verbatim even when inline images or sr-only text sit between words. Return only visible text hidden or overridden
  // inside those targets, or undefined to fall back to the full visible text if any text was dropped or reordered.
  const selfLabelledVisible = (el: Element, targets: readonly Element[]): string | undefined => {
    let lastTarget = -1;
    let hidden = "";
    let ok = true;
    const walk = (node: Node, masked: boolean) => {
      if (!ok) return;
      if (node.nodeType === 3) {
        const text = node.nodeValue!.replace(/[\r\n\t ]+/g, " ");
        if (!text.trim()) return;
        const idx = targets.findIndex((t) => t.contains(node));
        if (idx < 0 || idx < lastTarget) {
          ok = false;
          return;
        }
        lastTarget = idx;
        if (masked) hidden = hidden ? `${hidden} ${text.trim()}` : text.trim();
        return;
      }
      if (node.nodeType !== 1) return;
      const cur = node as Element;
      const tag = cur.tagName;
      if (tag === "SCRIPT" || tag === "STYLE" || tag === "NOSCRIPT" || tag === "TEMPLATE" || tag === "SVG" || tag === "svg" || tag === "KBD" || tag === "BR") return;
      if (cur.hasAttribute("hidden") || visuallyHidden(cur)) return;
      const nextMasked = masked || (cur !== el && (cur.getAttribute("aria-hidden") === "true" || Boolean((cur.getAttribute("aria-label") ?? "").trim())));
      for (const child of cur.childNodes) walk(child, nextMasked);
    };
    walk(el, false);
    return ok ? hidden : undefined;
  };

  const describe = (el: Element, label: string) => {
    const clean = label.replace(/\s+/g, " ").trim();
    return `${el.tagName.toLowerCase()}${el.id ? `#${el.id}` : ""}${el.classList.length ? `.${[...el.classList].slice(0, 3).join(".")}` : ""}${clean ? ` "${clean.slice(0, 40)}${clean.length > 40 ? "…" : ""}"` : ""}`;
  };

  const controlSelector =
    'button, a[href], input:not([type="hidden"]), select, textarea, summary, [role="button"], [role="link"], [role="checkbox"], [role="radio"], [role="switch"], [role="tab"], [role="menuitem"], [role="menuitemcheckbox"], [role="menuitemradio"], [role="option"], [role="combobox"], [role="textbox"], [role="searchbox"], [role="spinbutton"], [role="slider"], [role="treeitem"]';
  const pictureSelector = 'img, [role="img"]';

  const seen = new Set<Element>();
  const visit = (el: Element, kind: "control" | "picture") => {
    if (seen.has(el)) return;
    seen.add(el);
    if (optedOut(el) || !inTree(el, kind === "picture")) return;

    const targets = labelledByTargets(el);
    const labelledBy = labelledByText(targets);
    const ariaLabel = el.getAttribute("aria-label") ?? "";
    const hasExplicitAria = Boolean(labelledBy.trim() || ariaLabel.trim());
    const nativeLabels = (el as HTMLInputElement).labels ? [...(el as HTMLInputElement).labels!] : [];

    let name = "";
    if (labelledBy.trim()) name = labelledBy;
    else if (ariaLabel.trim()) name = ariaLabel;
    else if (el.tagName === "IMG" || (el.tagName === "INPUT" && (el as HTMLInputElement).type === "image")) {
      const alt = el.getAttribute("alt") ?? "";
      if (alt.trim()) name = alt;
    } else if (nativeLabels.length > 0) {
      name = nativeLabels.map((lbl) => textFrom(lbl, { ignoreHidden: false, skipEl: el, visibleOnly: false })).filter((t) => t.trim()).join(" ");
    } else if (isButtonInput(el)) {
      const value = el.getAttribute("value");
      if (value !== null) name = value.trim() ? value : "";
      else if (el.type === "submit") name = "Submit";
      else if (el.type === "reset") name = "Reset";
    } else if (el.tagName === "SVG" || el.tagName === "svg") {
      name = svgTitle(el);
    }

    if (!name.trim() && kind === "control" && supportsContentName(el)) {
      name = textFrom(el, { ignoreHidden: false, visibleOnly: false });
    }
    if (!name.trim()) {
      const role = roleOf(el);
      if (el.tagName === "INPUT" || el.tagName === "TEXTAREA" || valueRoles.has(role)) {
        const placeholder = el.getAttribute("placeholder") ?? "";
        if (placeholder.trim()) name = placeholder;
      }
      if (!name.trim()) {
        const title = el.getAttribute("title") ?? "";
        if (title.trim()) name = title;
      }
    }

    let visible: string | undefined;
    if (kind === "control" && hasExplicitAria) {
      let shown = "";
      if (supportsContentName(el)) {
        const selfOnly =
          Boolean(labelledBy.trim()) &&
          targets.every((t) => el.contains(t) && !(t.getAttribute("aria-label") ?? "").trim());
        const scoped = selfOnly ? selfLabelledVisible(el, targets) : undefined;
        shown = scoped !== undefined ? scoped : textFrom(el, { ignoreHidden: false, visibleOnly: true });
      } else if (isButtonInput(el)) {
        shown = el.getAttribute("value") ?? "";
      } else if (nativeLabels.length > 0) {
        const labelTargets = targets.filter((t) => nativeLabels.some((lbl) => lbl.contains(t)));
        const targetShown = labelTargets
          .map((t) => textFrom(t, { ignoreHidden: false, skipEl: el, visibleOnly: true }))
          .filter((t) => t.trim())
          .join(" ");
        shown =
          targetShown ||
          nativeLabels.map((lbl) => textFrom(lbl, { ignoreHidden: false, skipEl: el, visibleOnly: true })).filter((t) => t.trim()).join(" ");
      }
      if (shown.trim()) visible = shown;
    }

    results.push({
      ref: ref(el),
      element: describe(el, visible || name),
      kind,
      name,
      ...(visible !== undefined ? { visible } : {}),
    });
  };

  for (const el of document.querySelectorAll(controlSelector)) visit(el, "control");
  for (const el of document.querySelectorAll(pictureSelector)) visit(el, "picture");
  return results;
}

function judgeAccessibleNames(collected: readonly CollectedName[]): PageIssue[] {
  const issues: PageIssue[] = [];
  for (const item of collected) {
    const fault = nameFault(item.name, item.visible);
    if (!fault) continue;
    issues.push({
      rule: "accessible-name",
      element: item.element,
      detail: item.name.trim() ? `${item.kind}'s accessible name ${JSON.stringify(item.name)} ${fault}` : `${item.kind}'s accessible name ${fault}`,
      ref: item.ref,
    });
  }
  return issues;
}

function findAccessibleNameIssues(): PageIssue[] {
  return judgeAccessibleNames(collectAccessibleNames());
}
