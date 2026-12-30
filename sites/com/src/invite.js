// /p/<code>: who an invite is from, on the page and in the link preview Messages shows.
import { BROKEN, noAndroidYet, page, previewTitle, previewWords } from "./invite-words.js";

const CODE = /^[A-Za-z0-9_-]{1,64}$/;

/** `{ name, handle }`; null when no pal has that code; undefined when we couldn't look, so the page stays general. */
export async function inviter(code, env) {
  if (!CODE.test(code)) return null;
  try {
    return await env.DB.prepare("SELECT name, handle FROM accounts WHERE invite_code = ?1 OR id = (SELECT account_id FROM invites WHERE code = ?1)").bind(code.toLowerCase()).first();
  } catch (err) {
    console.error("invite lookup failed", err?.message);
    return undefined;
  }
}

/** They tapped Get Poopalz, so whoever invited them can see it was opened. A link preview never gets here. */
export async function markOpened(code, env) {
  if (!CODE.test(code ?? "")) return;
  try {
    await env.DB.prepare("UPDATE invites SET opened_at = ?1 WHERE code = ?2 AND opened_at IS NULL").bind(new Date().toISOString(), code.toLowerCase()).run();
  } catch (err) {
    console.error("couldn't mark the invite opened", err?.message);
  }
}

/** Puts the inviter's name through the page. Text goes in with `setInnerContent`, which escapes it. */
export function personalise(rewriter, code, from, origin) {
  const say = (words) => ({ element: (el) => { el.setInnerContent(words); } });
  const set = (name, value) => ({ element: (el) => { el.setAttribute(name, value); } });
  if (from === null) {
    return rewriter
      .on("title", say(BROKEN.title)).on('meta[property="og:title"]', set("content", BROKEN.title))
      .on('meta[property="og:description"]', set("content", BROKEN.words)).on('meta[name="description"]', set("content", BROKEN.words))
      .on("[data-invite-title]", say(BROKEN.title)).on("[data-invite-words]", say(BROKEN.words))
      .on("[data-android-title]", say(BROKEN.title)).on("[data-android-words]", say(BROKEN.noAndroidYet))
      .on("[data-invite]", { element: (el) => { el.remove(); } })
      // Poopalz can still be got while they wait for a new link.
      .on("[data-invite-dead]", { element: (el) => { el.removeAttribute("hidden"); } });
  }
  rewriter.on("[data-invite-code]", say(code)).on("[data-get]", set("href", `/get?invite=${code}&go=1`))
    .on("[data-android]", set("href", `/android?invite=${code}`)).on("[data-invite-qr]", set("src", `/p/${code}/qr.svg`))
    .on("input[name=invite]", set("value", code));
  if (!from) return rewriter;
  const { title, words } = page(from);
  return rewriter
    .on("title", say(previewTitle(from))).on('meta[property="og:title"]', set("content", previewTitle(from)))
    .on('meta[property="og:description"]', set("content", previewWords(from))).on('meta[name="description"]', set("content", previewWords(from)))
    .on('meta[property="og:url"]', set("content", `${origin}/p/${code}`))
    .on('meta[property="og:image"]', set("content", `${origin}/p/${code}/card.png`))
    .on('meta[property="og:image:alt"]', set("content", `Two poo pals high-fiving, with the words: ${title}`))
    .on("[data-invite-title]", say(title)).on("[data-invite-words]", say(words)).on("[data-android-words]", say(noAndroidYet(from)));
}
