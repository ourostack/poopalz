// poopalz.com: static site plus /get, the beta and Android lists, pal invite links and the app-site-association file.
import { handleBeta, handleConfig, handleWaitlist } from "./beta.js";
import { appStorePage, handleGet } from "./get.js";
import { toHttps } from "../../https.js";

const AASA = JSON.stringify({ applinks: { details: [{ appIDs: ["743GT2AJ24.com.poopalz.app"], components: [{ "/": "/p/*" }, { "/": "/signin" }] }] } });

const getApp = (env) => ({
  bundleId: env.APP_BUNDLE_ID, testflight: env.PUBLIC_TESTFLIGHT_URL, play: env.PLAY_PACKAGE,
  home: "/#get", waitlist: "/android", invite: "/p/",
});

/** A page that changes once the app is in the App Store: the TestFlight notes go, and Safari's app banner comes. */
async function storePage(path, url, env) {
  // A new request, without the browser's If-None-Match: a "not modified" would keep the page from before the launch.
  const [page, store] = await Promise.all([env.ASSETS.fetch(new Request(new URL(path, url))), appStorePage(getApp(env))]);
  const headers = new Headers(page.headers);
  headers.set("cache-control", "public, max-age=0, must-revalidate, no-transform");
  const res = new Response(page.body, { status: page.status, headers });
  if (!store) return res;
  headers.delete("etag");
  return new HTMLRewriter()
    .on("[data-until-live]", { element: (el) => el.remove() })
    .on("head", { element: (el) => el.append(`<meta name="apple-itunes-app" content="app-id=${store.id}, app-argument=${url.origin}${url.pathname}">`, { html: true }) })
    .transform(new Response(res.body, { status: res.status, headers }));
}

export default {
  async fetch(request, env) {
    const secure = toHttps(request);
    if (secure) return secure;
    const url = new URL(request.url);
    const path = url.pathname;

    if (path === "/.well-known/apple-app-site-association" || path === "/apple-app-site-association") {
      return new Response(AASA, { status: 200, headers: { "content-type": "application/json", "cache-control": "public, max-age=3600" } });
    }
    if (path === "/get") return handleGet(request, getApp(env));
    if (path === "/api/beta") return handleBeta(request, env);
    if (path === "/api/waitlist") return handleWaitlist(request, env);
    if (path === "/api/config") return handleConfig(env);
    if (path.startsWith("/api/")) return new Response("Not found", { status: 404 });
    if (path === "/") return storePage("/", url, env);
    // /p/<code>: one landing page; the page reads the code from the address.
    if (/^\/p\/[^/]+\/?$/.test(path)) return storePage("/p", url, env);
    return env.ASSETS.fetch(request);
  },
};
