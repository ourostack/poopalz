// Typed straight quotes become printed ones (’ “ ”) in the built pages, so nobody has to type them in the source. What
// the app itself shows keeps the app's own characters: a notification, code, and anything in a script or a drawing.
import { readFile, readdir, writeFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";

const KEPT = /^<(script|style|svg|code|pre|textarea|div(?=[^>]*\sclass="(?:[^"]*\s)?notice[\s"]))\b/;
const INLINE = /^<\/?(a|abbr|b|button|code|em|i|small|span|strong|sup)\b/;

export const curly = (html) => {
  let before = "", kept = "", depth = 0;
  return html.split(/(<!--[\s\S]*?-->|<(?:"[^"]*"|'[^']*'|[^'">])*>)/).map((part, i) => {
    if (i % 2) {
      if (kept) {
        if (new RegExp(`^<${kept}\\b`).test(part)) depth += 1;
        else if (part === `</${kept}>` && --depth === 0) { before = kept === "code" ? "x" : ""; kept = ""; }
      } else if (KEPT.test(part)) [kept, depth] = [/^<(\w+)/.exec(part)[1], 1];
      else if (/^<img\b/.test(part)) before = "x";
      else if (!INLINE.test(part)) before = "";
      return part;
    }
    if (kept || !part) return part;
    return part.replace(/&#39;|&quot;|&[#\w]+;|[\s\S]/g, (character, at, all) => {
      if (/^&(?!#39;|quot;)./.test(character)) {
        before = character === "&nbsp;" ? " " : "x";
        return character;
      }
      const opens = (before === "" || /[\s(\[/“‘—–]/.test(before)) && !(character === "'" && /^\d0s/.test(all.slice(at + 1)));
      const out = character === "'" || character === "&#39;" ? (opens ? "‘" : "’") : character === '"' || character === "&quot;" ? (opens ? "“" : "”") : character;
      before = out;
      return out;
    });
  }).join("");
};

export const curlyQuotes = () => ({
  name: "curly-quotes",
  hooks: {
    "astro:build:done": async ({ dir }) => {
      const root = fileURLToPath(dir);
      for (const file of (await readdir(root, { recursive: true })).filter((name) => name.endsWith(".html"))) {
        const html = await readFile(root + file, "utf8");
        await writeFile(root + file, curly(html));
      }
    },
  },
});
