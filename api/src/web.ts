import { ApiError, errorResponse } from "./http";
import { KINDS } from "./types";

const WEB_APP = "app.poopalz.com";

/**
 * Whether a page of the web app sent this. A browser writes `Origin` itself, so no other site's page can claim it. A script
 * can, so it's no proof of who is asking.
 */
export const fromWebApp = (request: Request): boolean => request.headers.get("origin") === `https://${WEB_APP}`;

/** Where a sign-in email's link opens: the app it was asked for in. Never an address the request gave us, or anybody could have us email a link to their site. */
export const linkHost = (request: Request): string => (fromWebApp(request) ? WEB_APP : "poopalz.com");

type Fetch<Env> = (request: Request, env: Env, exec: ExecutionContext) => Promise<Response>;

/** A loo's address, the only one that answers with a socket. */
const LOO = /^\/v1\/drops\/[^/]+\/play$/;

/**
 * A page on some other site. It can send some requests without the browser asking us first, and so have us email somebody
 * or mark an invite opened. Every browser puts `Origin` on a POST. On a plain GET, such as a picture's, there's only
 * `Sec-Fetch-Site`, which is "none" for an address somebody typed and which Safari sends from 16.4: from an older one that
 * GET looks like a phone app's, which sends neither. A loo's socket is let by in case an app's says something here: it
 * needs a token in a header, which no page can put on one.
 */
const fromOtherSite = (request: Request): boolean => {
  const fromPage = request.headers.has("origin") || (request.headers.get("sec-fetch-site") ?? "none") !== "none";
  const socket = request.headers.get("upgrade")?.toLowerCase() === "websocket" && LOO.test(new URL(request.url).pathname);
  return fromPage && !fromWebApp(request) && !socket;
};

/** Lets the web app's pages call the API and read its answers, and turns away what a browser says came from any other site, before anything happens. A phone app gets the same answer as without it. */
export const openToWebApp = <Env>(answer: Fetch<Env>): Fetch<Env> => async (request, env, exec) => {
  if (fromOtherSite(request)) return errorResponse(new ApiError(403, "other_site", "Only the Poopalz app can ask for that."));
  if (!fromWebApp(request)) return answer(request, env, exec);
  const headers = { "access-control-allow-origin": `https://${WEB_APP}`, vary: "Origin" };
  if (request.method === "OPTIONS") {
    return new Response(null, {
      status: 204,
      headers: {
        ...headers,
        "access-control-allow-methods": "GET, POST, PUT, PATCH, DELETE",
        "access-control-allow-headers": `authorization, content-type, ${KINDS}`,
        "access-control-max-age": "3600",
      },
    });
  }
  const response = await answer(request, env, exec);
  // A loo's socket. Browsers read no such headers on one.
  if (response.webSocket) return response;
  const open = new Response(response.body, response);
  for (const [name, value] of Object.entries({ ...headers, "access-control-expose-headers": "retry-after" })) open.headers.set(name, value);
  return open;
};
