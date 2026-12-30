export { settleHtml, since, until };
export type { LiveFact, LiveFacts };

// Plain functions with no hooks and nothing to install, so a Worker, a build script and a Server Component can all call
// them. The attribute they leave on a line they keep is the one Ouro check's for-now rule reads.

/**
 * What the source says now: the version that is out (`"1.2"`), `true` when it has happened, `false` when it hasn't, or
 * `null` when the source didn't answer.
 */
type LiveFact = string | boolean | null;

/** The changing facts, by the name the page uses for them. */
type LiveFacts = Record<string, LiveFact>;

const READ = "data-ouro-read";
const VERSION = /^v?(\d+(?:\.\d+)*)$/i;
const VOID = /^(?:area|base|br|col|embed|hr|img|input|link|meta|source|track|wbr)$/;

const fail = (what: string, fix: string) => new Error(`[ouro-ui] live-facts: ${what}. Fix: ${fix}.`);

/** Whether a rule has been reached, or null when the source can't say. */
function reached(rule: string, facts: LiveFacts): boolean | null {
  const [name, version, ...rest] = rule.trim().split(/\s+/);
  const wanted = version === undefined ? null : VERSION.exec(version)?.[1];
  if (!name || wanted === undefined || rest.length) throw fail(`"${rule}" is not a fact, or a fact and a version`, `write "app-store" or "app-store 1.2"`);
  if (!Object.hasOwn(facts, name)) throw fail(`the page uses "${name}", which was not given`, `pass { "${name}": … } from its source`);
  const now = facts[name]!;
  if (now === null || now === "") return null;
  if (now === false) return false;
  if (wanted === null) return true;
  const out = typeof now === "string" ? VERSION.exec(now.trim())?.[1] : undefined;
  if (out === undefined) return null;
  const have = out.split(".").map(Number);
  const need = wanted.split(".").map(Number);
  const gap = need.map((part, i) => (have[i] ?? 0) - part).find(Boolean) ?? 0;
  return gap >= 0;
}

/**
 * Whether to show a line that is only true until something happens. Gives the attributes to put on the line, or null
 * once it has happened, or when the source didn't answer. In a page that isn't React, write `data-ouro-until` on the
 * line and use `settleHtml` instead.
 *
 * @group App setup
 * @see https://ui.ouroboros.bot/docs/settle-html
 * @example
 * const coming = until("app-store 1.2", { "app-store": await appStoreVersion(app) });
 * return coming && <p {...coming}>Version 1.2 is on its way to the App Store.</p>;
 */
function until(rule: string, facts: LiveFacts): { "data-ouro-read": string } | null {
  return reached(rule, facts) === false ? { [READ]: rule } : null;
}

/**
 * Whether to show a line that is only true from when something happens. Gives the attributes to put on the line, or
 * null before then, or when the source didn't answer. In a page that isn't React, write `data-ouro-since` on the line
 * and use `settleHtml` instead.
 *
 * @group App setup
 * @see https://ui.ouroboros.bot/docs/settle-html
 * @example
 * const out = since("app-store 1.2", { "app-store": await appStoreVersion(app) });
 * return out && <p {...out}>Split a bill in one tap.</p>;
 */
function since(rule: string, facts: LiveFacts): { "data-ouro-read": string } | null {
  return reached(rule, facts) === true ? { [READ]: rule } : null;
}

interface Tag {
  start: number;
  end: number;
  name: string;
  kind: "open" | "close" | "alone";
}

/**
 * Every tag of the page, leaving out comments and what script, style and textarea hold.
 *
 * @claim "Every tag of the page, leaving out comments" registry/ouro/lib/ouro/live-facts.test.ts verify:testExists(registry/ouro/lib/ouro/live-facts.test.ts::settleHtml > reads tags only, not comments, scripts or another attribute's words)
 */
function tagsOf(html: string): Tag[] {
  const tags: Tag[] = [];
  let inTitle = false;
  const pattern = /<!--[\s\S]*?--!?>|<(script|style|textarea)(?=[\s/>])[\s\S]*?<\/\1\s*>|<(\/?)([a-z][^\s/>]*)(?:"[^"]*"|'[^']*'|[^"'>])*>/gi;
  for (const { 0: text, 2: slash, 3: name, index } of html.matchAll(pattern)) {
    if (name === undefined) continue;
    const lower = name.toLowerCase();
    // A title holds only text, whatever it looks like.
    if (inTitle && !(slash && lower === "title")) continue;
    inTitle = !slash && lower === "title";
    tags.push({ start: index, end: index + text.length, name: lower, kind: slash ? "close" : VOID.test(lower) || text.endsWith("/>") ? "alone" : "open" });
  }
  return tags;
}

/** The index of the tag that ends the one at `from`. Read whether or not the line stays, so a line that can't be taken away fails today, not on the day it should go. */
function endOf(tags: Tag[], from: number, html: string): number {
  const open: string[] = [];
  for (let i = from; i < tags.length; i++) {
    const { kind, name } = tags[i]!;
    if (kind === "open") open.push(name);
    else if (kind === "close" && open.pop() !== name) break;
    if (!open.length) return i;
  }
  const { start, end } = tags[from]!;
  throw fail(`${html.slice(start, end)} has no clear end`, "give it and everything inside it closing tags");
}

/** A tag's attributes by their lower-case names. The tag's own name keeps its "<", so it can't be read as one. */
function attributesOf(tag: string): Record<string, string> {
  const attributes: Record<string, string> = {};
  for (const [, name, , double, single, bare] of tag.matchAll(/([^\s=/>"']+)(\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+)))?/g)) {
    attributes[name!.toLowerCase()] = double ?? single ?? bare ?? "";
  }
  return attributes;
}

const escapeText = (text: string) => text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");

/**
 * Settles a page's HTML against what is true now, as it is served or built, so nobody has to edit it when that changes.
 * Served from a Worker, a page changes with its source. A built page changes at its next build, so build it on a schedule.
 * Reach for it when a page says which version is out, or what is coming.
 *
 * On any element, `data-ouro-until="app-store 1.2"` keeps it until that version is out and then removes it,
 * `data-ouro-since="app-store 1.2"` leaves it out until then, and `data-ouro-fact="app-store"` fills it with the value.
 * Without a version (`data-ouro-until="app-store"`), the rule waits for the fact to be anything but `false`. When the
 * source didn't answer (`null`), all three are left out, so the page never guesses.
 *
 * In React, call `until` and `since` where you render the line.
 *
 * @claim "all three are left out, so the page never guesses" registry/ouro/lib/ouro/live-facts.test.ts verify:testExists(registry/ouro/lib/ouro/live-facts.test.ts::settleHtml > says nothing it can't know when the source didn't answer, or gave no version to compare)
 * @group App setup
 * @see https://ui.ouroboros.bot/docs/settle-html
 * @example
 * // A Cloudflare Worker. The page has <p data-ouro-until="app-store 1.2">Version 1.2 is on its way.</p>
 * // appStoreVersion comes from github.com/ourostack/get-the-app: false when it is not out, and the last version it saw, or null, when Apple does not answer.
 * const [page, version] = await Promise.all([env.ASSETS.fetch(request), appStoreVersion(app)]);
 * const html = settleHtml(await page.text(), { "app-store": version });
 * return new Response(html, { headers: { "content-type": "text/html; charset=utf-8" } });
 */
function settleHtml(html: string, facts: LiveFacts): string {
  const tags = tagsOf(html);
  let settled = "";
  let at = 0;
  for (let i = 0; i < tags.length; i++) {
    const { start, end, kind } = tags[i]!;
    const tag = html.slice(start, end);
    const { "data-ouro-until": before, "data-ouro-since": after, "data-ouro-fact": fact, "data-ouro-read": read } = attributesOf(tag);
    if (before === undefined && after === undefined && fact === undefined) continue;
    if (fact !== undefined && kind === "alone") throw fail(`${tag} holds no text to fill in`, "put data-ouro-fact on an element with an end tag, such as a span");
    if (kind === "alone" && !VOID.test(tags[i]!.name)) throw fail(`${tag} is not closed in HTML by its slash`, "give it an end tag");
    const last = endOf(tags, i, html);
    const value = fact === undefined ? undefined : reached(fact, facts) === null ? null : facts[fact.trim()];
    if (fact !== undefined && value === undefined) throw fail(`data-ouro-fact="${fact}" names more than a fact`, "write the fact's name alone");
    const stays = [before === undefined || until(before, facts), after === undefined || since(after, facts), value === undefined || typeof value === "string"].every(Boolean);
    settled += html.slice(at, start);
    at = stays ? end : tags[last]!.end;
    if (stays) settled += read === undefined ? tag.replace(/\s*\/?>$/, (close) => ` ${READ}${close.trimStart()}`) : tag;
    if (stays && typeof value === "string") {
      settled += escapeText(value);
      at = tags[last]!.start;
    }
    if (!stays || value !== undefined) i = last;
  }
  return settled + html.slice(at);
}
