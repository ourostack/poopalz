// poopalz.com: static site plus /get, the beta and Android lists, pal invite links and the app-site-association file.
import { handleBeta, handleConfig, handleWaitlist } from "./beta.js";
import { renderSVG } from "uqr";
import { appStorePage, handleGet, platform, playPage } from "./get.js";
import { launchEmail } from "./invite-words.js";
import { inviter, markOpened, personalise } from "./invite.js";
import { tellEveryone, Unreachable } from "./waitlist.js";
import { toHttps } from "../../https.js";

const APP_ID = "743GT2AJ24.com.poopalz.app";
// webcredentials lets the app fill in a code that a text says is for poopalz.com ("@poopalz.com #123456").
const AASA = JSON.stringify({ applinks: { details: [{ appIDs: [APP_ID], components: [{ "/": "/p/*" }, { "/": "/signin" }] }] }, webcredentials: { apps: [APP_ID] } });

const getApp = (env) => ({
  bundleId: env.APP_BUNDLE_ID, testflight: env.PUBLIC_TESTFLIGHT_URL, play: env.PLAY_PACKAGE,
  home: "/#get", waitlist: "/android", invite: "/p/",
});

/** A page from `public/` with this visit's details: the App Store once the app is there, and who an invite is from. */
async function livePage(path, url, env, code) {
  // A new request, without the browser's If-None-Match: a "not modified" would keep the page as it was before.
  const [page, store, from] = await Promise.all([env.ASSETS.fetch(new Request(new URL(path, url))), appStorePage(getApp(env)), code !== undefined && inviter(code, env)]);
  const headers = new Headers(page.headers);
  headers.set("cache-control", "public, max-age=0, must-revalidate, no-transform");
  headers.set("vary", "sec-ch-ua-platform, user-agent");
  headers.delete("etag");
  const rewriter = new HTMLRewriter();
  // On the Android page a dead invite is no reason to turn someone away from the list.
  if (code !== undefined && !(from === null && path === "/android")) personalise(rewriter, code, from, url.origin);
  if (env.PLAY_PACKAGE) rewriter.on("[data-until-android]", { element: (el) => { el.remove(); } });
  if (store) {
    rewriter
      .on("[data-until-live]", { element: (el) => { el.remove(); } })
      .on("head", { element: (el) => { el.append(`<meta name="apple-itunes-app" content="app-id=${store.id}, app-argument=${url.origin}${url.pathname}">`, { html: true }); } });
  }
  return rewriter.transform(new Response(page.body, { status: page.status, headers }));
}

/** The picture for an invite's link preview. Drawn once an hour at most; anything wrong gives the usual picture. */
async function inviteCard(code, url, env, ctx) {
  const key = new Request(`${url.origin}/p/${code.toLowerCase()}/card.png`);
  const kept = await caches.default.match(key);
  if (kept) return kept;
  const from = await inviter(code, env);
  if (!from) return env.ASSETS.fetch(new Request(new URL("/og.png", url)));
  const [{ card }, pals] = await Promise.all([import("./card.js"), env.ASSETS.fetch(new Request(new URL("/img/pals-high-five.svg", url))).then((r) => r.text())]);
  const res = new Response(await card(from, pals), { headers: { "content-type": "image/png", "cache-control": "public, max-age=3600" } });
  ctx.waitUntil(caches.default.put(key, res.clone()));
  return res;
}

export default {
  async fetch(request, env, ctx) {
    const secure = toHttps(request);
    if (secure) return secure;
    const url = new URL(request.url);
    const path = url.pathname;

    if (path === "/.well-known/apple-app-site-association" || path === "/apple-app-site-association") {
      return new Response(AASA, { status: 200, headers: { "content-type": "application/json", "cache-control": "public, max-age=3600" } });
    }
    if (path === "/get") {
      const invite = url.searchParams.get("invite");
      if (invite && (url.searchParams.has("go") || (platform(request) === "android" && env.PLAY_PACKAGE))) ctx.waitUntil(markOpened(invite, env));
      return handleGet(request, getApp(env));
    }
    if (path === "/api/beta") return handleBeta(request, env);
    if (path === "/api/waitlist") return handleWaitlist(request, env);
    if (path === "/api/config") return handleConfig(env);
    if (path.startsWith("/api/")) return new Response("Not found", { status: 404 });
    if (path === "/" || path === "/beta") return livePage(path, url, env);
    if (path === "/android") {
      const invite = url.searchParams.get("invite") ?? undefined;
      return env.PLAY_PACKAGE ? Response.redirect(playPage(getApp(env), invite), 302) : livePage("/android", url, env, invite);
    }
    // An invite that lost its code is a broken one.
    if (path === "/p" || path === "/p/") return livePage("/p", url, env, "");
    const [, code, picture] = /^\/p\/([^/]+?)(?:\/(card\.png|qr\.svg))?\/?$/.exec(path) ?? [];
    if (picture === "card.png") return inviteCard(code, url, env, ctx);
    if (picture) return new Response(renderSVG(`${url.origin}/p/${code}`, { blackColor: "#441400", border: 1 }), { headers: { "content-type": "image/svg+xml", "cache-control": "public, max-age=86400" } });
    if (code) return livePage(platform(request) === "android" && !env.PLAY_PACKAGE ? "/android" : "/p", url, env, code);
    return env.ASSETS.fetch(request);
  },

  /** Every hour, once Poopalz is on Google Play: tells the Android list. */
  async scheduled(_event, env) {
    if (!env.PLAY_PACKAGE) return;
    const from = { email: env.EMAIL_FROM, name: "Poopalz" };
    await tellEveryone(env.DB, {
      async email(to, code) {
        // A pal who has left since takes their invite with them.
        const link = `https://poopalz.com/${code && await inviter(code, env) !== null ? `p/${code}` : "get"}`;
        try {
          await env.EMAIL.send({ from, to, ...launchEmail(link) });
        } catch (err) {
          if (["E_DELIVERY_FAILED", "E_RECIPIENT_SUPPRESSED"].includes(err?.code)) throw new Unreachable(err.code);
          throw err?.code === "E_INTERNAL_SERVER_ERROR" ? new Error(err.code) : err;
        }
      },
    });
  },
};
