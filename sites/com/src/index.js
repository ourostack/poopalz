// poopalz.com: static site plus the beta invite API, pal invite links and the app-site-association file.
import { handleBeta, handleConfig } from "./beta.js";

const AASA = JSON.stringify({ applinks: { details: [{ appIDs: ["743GT2AJ24.com.poopalz.app"], components: [{ "/": "/p/*" }, { "/": "/signin" }] }] } });

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const path = url.pathname;

    if (path === "/.well-known/apple-app-site-association" || path === "/apple-app-site-association") {
      return new Response(AASA, { status: 200, headers: { "content-type": "application/json", "cache-control": "public, max-age=3600" } });
    }
    if (path === "/api/beta") return handleBeta(request, env);
    if (path === "/api/config") return handleConfig(env);
    if (path.startsWith("/api/")) return new Response("Not found", { status: 404 });

    // /p/<code>: one landing page; the page reads the code from the address.
    if (/^\/p\/[^/]+\/?$/.test(path)) {
      const page = await env.ASSETS.fetch(new Request(new URL("/p", url), request));
      const headers = new Headers(page.headers);
      headers.set("cache-control", "public, max-age=0, must-revalidate, no-transform");
      // Its own status: a 304 has no body, so answering 200 with it gave whoever opened an invite twice a blank page.
      return new Response(page.body, { status: page.status, headers });
    }
    return env.ASSETS.fetch(request);
  },
};
