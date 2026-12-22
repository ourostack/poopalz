// Both websites answer plain HTTP with a permanent redirect to the same address over HTTPS. Null for any other request.
// Only on the sites' own names, so `wrangler dev` on localhost still answers.
export function toHttps(request) {
  const url = new URL(request.url);
  if (url.protocol !== "http:" || !/(^|\.)poopalz\.(com|org)$/.test(url.hostname)) return null;
  url.protocol = "https:";
  return Response.redirect(url.href, 301);
}
