// poopalz.com: static site plus /get, the beta and Android lists, pal invite links and the app-site-association file.
import { handleBeta, handleConfig, handleWaitlist } from "./beta.js";
import { renderSVG } from "uqr";
// /get, the Android list and the contact in an invite link are shared with other apps' sites: ourostack/get-the-app.
import { appStorePage, cloudflareEmail, handleContactScript, handleGet, platform, playPage, tellEveryone } from "get-the-app";
import { launchEmail } from "./invite-words.js";
import { inviter, markOpened, personalise } from "./invite.js";
import { settleHtml } from "../../shared/lib/ouro/live-facts.ts";

const APP_ID = "743GT2AJ24.com.poopalz.app";
// webcredentials lets the app fill in a code that a text says is for poopalz.com ("@poopalz.com #123456").
const AASA = JSON.stringify({ applinks: { details: [{ appIDs: [APP_ID], components: [{ "/": "/p/*" }, { "/": "/signin" }] }] }, webcredentials: { apps: [APP_ID] } });

// Lets Android open poopalz.com's links in Poopalz, and in no other app: it checks the key the app was signed with. The
// key is in the repository's android-signing environment. Google signs again what it hands out, so its key goes here too
// once Poopalz is on Google Play, unless it's given this one.
const ASSET_LINKS = JSON.stringify([{
  relation: ["delegate_permission/common.handle_all_urls"],
  target: { namespace: "android_app", package_name: "com.poopalz.app", sha256_cert_fingerprints: ["FE:C9:05:1E:4D:7B:EB:9A:B1:67:D0:3C:49:20:06:AE:EC:7F:0E:19:E2:3E:A1:44:1E:3A:20:30:D2:6F:23:9D"] },
}]);

/** Something that follows links by itself, such as a preview or a browser loading ahead. */
const isRobot = (request) => request.method !== "GET" || /prefetch|prerender/i.test(request.headers.get("sec-purpose") ?? "")
  || /bot[/;-]|externalhit|crawler|spider/i.test(request.headers.get("user-agent") ?? "");

const getApp = (env) => ({
  bundleId: env.APP_BUNDLE_ID, testflight: env.PUBLIC_TESTFLIGHT_URL, play: env.PLAY_PACKAGE,
  home: "/#get", waitlist: "/android", invite: "/p/",
});

// The invite stays out of Google Play's address, or Google would know who invited whom. Its page copies it instead, to
// paste in the app after the install, so an invite always goes by that page first.
const go = (location) => new Response(null, { status: 302, headers: { location, "cache-control": "no-store", vary: "sec-ch-ua-platform, user-agent" } });
const toPlay = (env) => go(playPage(getApp(env)));
const toInvite = (code, url) => go(`${url.origin}/p/${encodeURIComponent(code)}`);

/** A page from `pages/` with this visit's details: the App Store once the app is there, and who an invite is from. */
async function livePage(path, url, env, request, code) {
  // A new request, without the browser's If-None-Match: a "not modified" would keep the page as it was before.
  const [page, store, from] = await Promise.all([env.ASSETS.fetch(new Request(new URL(path, url))), appStorePage(getApp(env)), code !== undefined && inviter(code, env)]);
  const headers = new Headers(page.headers);
  headers.set("cache-control", "public, max-age=0, must-revalidate, no-transform");
  headers.set("vary", "sec-ch-ua-platform, user-agent");
  headers.delete("etag");
  const rewriter = new HTMLRewriter();
  if (code !== undefined) personalise(rewriter, code, from, url.origin);
  // Only a visit that brought an invite is told it's kept.
  else rewriter.on("[data-invite]", { element: (el) => { el.remove(); } });
  if (store) rewriter.on("head", { element: (el) => { el.append(`<meta name="apple-itunes-app" content="app-id=${store.id}, app-argument=${url.origin}${url.pathname}">`, { html: true }); } });
  // The lines about what isn't out yet go by what /get does: no App Store page means it still sends iPhones to TestFlight.
  // An Android phone that gets it from Google Play is never told so. An iPad says it's a Mac, so everyone else is.
  const html = settleHtml(await page.text(), { "app-store": Boolean(store) || (Boolean(env.PLAY_PACKAGE) && platform(request) === "android"), "google-play": Boolean(env.PLAY_PACKAGE) });
  return rewriter.transform(new Response(html, { status: page.status, headers }));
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
    const url = new URL(request.url);
    const path = url.pathname;

    if (path === "/.well-known/apple-app-site-association" || path === "/apple-app-site-association") {
      return new Response(AASA, { status: 200, headers: { "content-type": "application/json", "cache-control": "public, max-age=3600" } });
    }
    if (path === "/.well-known/assetlinks.json") {
      return new Response(ASSET_LINKS, { status: 200, headers: { "content-type": "application/json", "cache-control": "public, max-age=3600" } });
    }
    if (path === "/get") {
      const invite = url.searchParams.get("invite");
      if (invite && !isRobot(request) && url.searchParams.has("go")) ctx.waitUntil(markOpened(invite, env));
      if (invite && platform(request) === "android" && env.PLAY_PACKAGE) return url.searchParams.has("go") ? toPlay(env) : toInvite(invite, url);
      return handleGet(request, getApp(env));
    }
    // What app.js loads to read the phone or email after an invite link's #.
    if (path === "/contact.js") return handleContactScript();
    if (path === "/api/beta") return handleBeta(request, env);
    if (path === "/api/waitlist") return handleWaitlist(request, env);
    if (path === "/api/config") return handleConfig(env);
    if (path.startsWith("/api/")) return new Response("Not found", { status: 404 });
    if (path === "/" || path === "/beta") return livePage(path, url, env, request);
    if (path === "/android") {
      const invite = url.searchParams.get("invite") || undefined;
      if (env.PLAY_PACKAGE) return invite ? toInvite(invite, url) : toPlay(env);
      return livePage("/android", url, env, request, invite);
    }
    const [, sent, picture] = /^\/p\/([^/]+?)(?:\/(card\.png|qr\.svg))?\/?$/.exec(path) ?? [];
    // An invite that lost its code is a broken one.
    const code = path === "/p" || path === "/p/" ? "" : sent;
    if (picture === "card.png") return inviteCard(code, url, env, ctx);
    if (picture) return new Response(renderSVG(`${url.origin}/p/${code}`, { blackColor: "#441400", border: 4 }), { headers: { "content-type": "image/svg+xml", "cache-control": "public, max-age=86400" } });
    if (code !== undefined) return livePage(platform(request) === "android" && !env.PLAY_PACKAGE ? "/android" : "/p", url, env, request, code);
    return env.ASSETS.fetch(request);
  },

  /** Every hour, once Poopalz is on Google Play: tells the Android list. */
  async scheduled(_event, env) {
    if (!env.PLAY_PACKAGE) return;
    const from = { email: env.EMAIL_FROM, name: "Poopalz" };
    await tellEveryone(env.DB, {
      // A pal who has left since takes their invite with them.
      email: cloudflareEmail(env.EMAIL, async (code) => ({ from, ...launchEmail(`https://poopalz.com/${code && await inviter(code, env) !== null ? `p/${code}` : "get"}`) })),
    });
  },
};
