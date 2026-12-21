export { findTextIssues };

import type { PageIssue } from "./size-check.ts";

// Runs in the page (page.evaluate), so nothing in it may close over anything outside its function. Text that is a bug
// once a person reads it, found by pattern in what the page shows or says: each drawn text node, and an element's title
// and aria-label. Code (code, pre, kbd, samp, var), scripts, editable text and anything not drawn are left out.
//
//   leaked-value   a value the program meant for itself: [object Object], an unfilled template ({{name}}, ${name}), a
//                  translation key (settings.profile.saveButton), lorem ipsum, a developer's note (TODO:, TODO(, FIXME, XXX:; a bare
//                  TODO is a board's column), console.log, NaN, and undefined or null where a value goes: alone, after a
//                  label ("Owner: null"), twice ("undefined undefined"), after a greeting's comma ("Hello, undefined"),
//                  or beside a number or a currency ("$null", "undefined%"); in a sentence ("returns null") it is a word
//   odd-timestamp  a time no person should read: Invalid Date, the Unix epoch (1 January 1970, or 31 December 1969 west
//                  of Greenwich), year 0000, 0001 or 9999, a raw epoch number (10 or 13 digits, 2017 to 2033) as the
//                  whole text or after a time's label ("Updated", "at", "Last seen"; elsewhere it is an order or a
//                  message number), a machine timestamp (2026-11-09T13:17), Date's own string (GMT+0000 (…)), or a negative age ("-3
//                  minutes ago", "in -2 days"). No date is judged against the clock, so a run gives the same answer on
//                  any day.
//
//   machine-id     an identifier a machine reads and no person can: a GUID, a hex run of 7 or more characters with a
//                  letter and a digit (a commit hash, a record id), or a token of 20 or more letters and digits that
//                  switches between them as a random string does (base64). Shown nowhere a person reads, a monospace
//                  font and a label ("commit") included: a person is shown a name, a title, a time or plain words, and
//                  an id belongs in code, a log, or behind a developer's copy button. Words, dates, versions (1.3.881),
//                  colours (#ff00aa80), CamelCase names and hyphenated slugs of real words pass. Code in a <pre> or a CodeBlock is code and passes; a hash in a sentence's
//                  inline <code> is read by a person and is a finding.
//   unknown-value  "unknown" shown where a value goes: after a label ("Owner: unknown"), as a status ("Status unknown"), or
//                  twice ("unknown unknown"); in a sentence ("the unknown") it is a word. A page that means it says so
//                  with data-ouro-allow.
//
// An element opts out of a rule with data-ouro-allow="<rule ids>" and a reason in data-ouro-allow-why, as the other rules
// do: a page about the Unix epoch may show 1 January 1970, and a message list shows people's own words. `element` names
// the element by its words, the same at every size; `detail` says what it shows and where.

function findTextIssues(): PageIssue[] {
  const issues: PageIssue[] = [];
  const counter = window as unknown as { __ouroCheckRef?: number };
  const ref = (el: Element) => {
    counter.__ouroCheckRef = (counter.__ouroCheckRef ?? 0) + 1;
    const id = `t${counter.__ouroCheckRef}`;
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
  const files = "pdf|docx?|xlsx?|pptx?|key|pages|numbers|png|jpe?g|gif|webp|avif|heic|svg|txt|md|csv|json|zip|mp[34]|mov|wav|html?";
  const units = "s|secs?|seconds?|m|mins?|minutes?|h|hrs?|hours?|d|days?|w|wks?|weeks?|mo|months?|y|yrs?|years?";
  // undefined or null where a value goes, not as a word in a sentence.
  const slot = (word: string) =>
    new RegExp(
      [
        `(?<=^\\W*)${word}(?=\\W*$)`,
        `[:=] ?${word}\\b`,
        `\\b${word} ${word}\\b`,
        `, ${word}[!.]?$`,
        `[$€£¥#]${word}\\b|\\b${word} ?%|\\d ?${word}\\b|\\b${word} ?\\d`,
      ].join("|"),
    );
  // Each rule's kinds, the first that matches naming the finding. A pattern's leading guard (a start or a character
  // that is no part of a word) is trimmed from what the detail quotes.
  const kinds: Record<string, [string, RegExp][]> = {
    "leaked-value": [
      ["an object's default string", /\[object [A-Z]\w*\]/],
      ["an unfilled template", /\{\{[^{}]*\}\}|\$\{[^{}]*\}/],
      // The whole text is the key: dotted names, with a capital or an underscore that a domain or a file name lacks.
      ["a translation key", new RegExp(`^(?!.*\\.(?:${files})$)(?=[\\w:.]*[A-Z_])(?:[a-z]\\w*:)?[a-z]\\w*(?:\\.\\w+){2,}$`)],
      ["lorem ipsum", /\blorem ipsum\b/i],
      ["a developer's note", /\b(?:TODO|XXX)[:(]|\bFIXME\b/],
      ["debug output", /\bconsole\.(?:log|debug)\b/],
      ["NaN", /\bNaN\b/],
      ["undefined", slot("undefined")],
      ["null", slot("null")],
    ],
    "odd-timestamp": [
      ["an invalid date", /\binvalid date\b/i],
      ["the Unix epoch", /\b(?:0?1 Jan(?:uary)? 1970|Jan(?:uary)? 0?1,? 1970|31 Dec(?:ember)? 1969|Dec(?:ember)? 31,? 1969|1970-01-01|1969-12-31|0?1\/0?1\/1970|12\/31\/1969|31\/12\/1969)\b/],
      ["a year no one lives in", /\b(?:0000|0001|9999)-\d\d-\d\d\b|\b\d{1,2}\/\d{1,2}\/(?:0000|0001|9999)\b|\b[A-Z][a-z]{2,8}\.? \d{1,2},? (?:0000|0001|9999)\b/],
      ["a raw epoch number", /^1[5-9]\d{8}(?:\d{3})?$|\b(?:updated|edited|created|modified|changed|sent|seen|posted|joined|started|ended|due|since|at|on)\b:? 1[5-9]\d{8}(?:\d{3})?(?![\w.,])/i],
      ["a machine timestamp", /\b\d{4}-\d\d-\d\dT\d\d:\d\d/],
      ["Date's own string", /GMT[+-]\d{4} \([^)]*\)/],
      ["a negative age", new RegExp(`(?:^|[^\\w])[-−]\\d+(?:\\.\\d+)? ?(?:${units}) ago\\b|\\bin [-−]\\d`)],
    ],
    "unknown-value": [
      ["unknown after a label", /^[^.!?:=]{1,40}[:=] ?unknown\W*$/i],
      ["an unknown status", /^(?:status|state) unknown\W*$/i],
      ["unknown twice", /\bunknown unknown\b/i],
    ],
  };
  const sources: { el: Element; text: string; where: string }[] = [];
  const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
  for (let node = walker.nextNode(); node; node = walker.nextNode()) sources.push({ el: node.parentElement!, text: node.textContent!, where: "" });
  for (const el of document.body.querySelectorAll("[title], [aria-label], img[alt], [placeholder]")) {
    for (const name of ["title", "aria-label", "alt", "placeholder"]) sources.push({ el, text: el.getAttribute(name) ?? "", where: ` in its ${name}` });
  }
  const skip = 'code, pre, kbd, samp, var, script, style, noscript, template, textarea, [contenteditable]:not([contenteditable="false"])';
  // The first machine id in the words, and what kind it is.
  const guid = /(?<![\w-])[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}(?![\w-])/i;
  const hex = /(?<![\w#])(?=[0-9a-f]*\d)(?=[0-9a-f]*[a-f])[0-9a-f]{7,}(?!\w)/i;
  const token = /(?<![\w+/=-])[A-Za-z0-9+/_-]{20,}={0,2}(?![\w+/=-])/g;
  const machineId = (words: string): [string, string] | null => {
    const g = guid.exec(words);
    if (g) return ["a GUID", g[0]];
    const h = hex.exec(words);
    if (h) return ["a hex id", h[0]];
    for (const [t] of words.matchAll(token)) {
      if (!/\d/.test(t) || !/[a-z]/.test(t) || !/[A-Z]/.test(t)) continue;
      if (t.includes("/") && !/[+=]/.test(t)) continue;
      if (/[-_]/.test(t) && t.split(/[-_]/).some((part) => /^[A-Za-z]{4,}$/.test(part))) continue;
      const kind = (c: string) => (/\d/.test(c) ? 0 : /[a-z]/.test(c) ? 1 : /[A-Z]/.test(c) ? 2 : 3);
      let switches = 0;
      for (let i = 1; i < t.length; i++) if (kind(t.charAt(i)) !== kind(t.charAt(i - 1))) switches++;
      if (switches >= 6 && switches / t.length >= 0.3) return ["a token", t];
    }
    return null;
  };
  const found = new Map<Element, Set<string>>();
  const drawn = new Map<Element, boolean>();
  for (const { el, text, where } of sources) {
    const words = text.trim().replace(/\s+/g, " ");
    if (!words) continue;
    const skipped = el.closest(skip);
    // Code in a block is code; a hash in a sentence's inline <code> is still read by a person, so only machine-id judges it.
    const inline = skipped?.tagName === "CODE" && !skipped.closest('pre, [data-ouro="code-block"]') && !el.closest(skip.replace("code, ", ""));
    if (skipped && !inline) continue;
    if (!drawn.has(el)) drawn.set(el, el.getClientRects().length > 0 && getComputedStyle(el).visibility !== "hidden");
    if (!drawn.get(el)) continue;
    const done = found.get(el) ?? new Set<string>();
    const report = (rule: string, kind: string, shown: string) => {
      done.add(rule);
      found.set(el, done);
      // Named by the words a person sees, so a finding in its title or aria-label names it as one in its text does.
      const name = (el.textContent!.trim() || el.getAttribute("aria-label") || el.getAttribute("title") || el.getAttribute("alt") || el.getAttribute("placeholder")!).replace(/\s+/g, " ");
      issues.push({ ref: ref(el), rule, element: `${describe(el)} "${name.slice(0, 40)}${name.length > 40 ? "…" : ""}"`, detail: `shows ${kind}${where}: "${shown}"` });
    };
    if (!done.has("machine-id") && !optedOut(el, "machine-id")) {
      const id = machineId(words);
      if (id) report("machine-id", id[0], id[1]);
    }
    if (inline) continue;
    for (const [rule, list] of Object.entries(kinds)) {
      if (done.has(rule) || optedOut(el, rule)) continue;
      const hit = list.find(([, pattern]) => pattern.test(words));
      if (!hit) continue;
      report(rule, hit[0], hit[1].exec(words)![0].replace(/^[^\w[{$€£¥#−-]/, "").trim().replace(/[.,!?;:]$/, ""));
    }
  }
  return issues;
}
