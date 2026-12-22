// poopalz.org: a static site. The Worker only sends plain HTTP to HTTPS.
import { toHttps } from "../../https.js";

export default {
  fetch: (request, env) => toHttps(request) ?? env.ASSETS.fetch(request),
};
