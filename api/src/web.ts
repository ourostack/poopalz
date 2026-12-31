import { ApiError, errorResponse } from "./http";
import { KINDS } from "./types";

const WEB_APP = "app.poopalz.com";

/**
 * Whether a page of the web app sent this. A browser writes `Origin` itself, so no other site's page can claim it. A script
 * can, so it's no proof of who is asking.
 */
const fromWebApp = (request: Request): boolean => request.headers.get("origin") === `https://${WEB_APP}`;

/** Where a sign-in email's link opens: the app it was asked for in. Never an address the request gave us, or anybody could have us email a link to their site. */
export const linkHost = (request: Request): string => (fromWebApp(request) ? WEB_APP : "poopalz.com");

type Fetch<Env> = (request: Request, env: Env, exec: ExecutionContext) => Promise<Response>;

/**
 * A page on some other site. A browser names the site on every POST, even one it sends without asking first, so the page
 * could otherwise have us email or text somebody. A phone app names none. A socket is let by in case an app's does: it
 * needs a token in a header, which no page can send.
 */
const fromOtherSite = (request: Request): boolean =>
  request.headers.has("origin") && !fromWebApp(request) && request.headers.get("upgrade")?.toLowerCase() !== "websocket";

/** Lets the web app's pages call the API and read its answers, and turns every other site's away before anything happens. A phone app gets the same answer as without it. */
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
