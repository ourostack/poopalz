import assert from "node:assert/strict";
import { test } from "node:test";
import worker from "../src/index.js";

const invite = (headers = {}) => new Request("https://poopalz.com/p/k7qp2xwm", { headers });
const env = {
  ASSETS: {
    fetch: async (request) => {
      assert.equal(new URL(request.url).pathname, "/p");
      return request.headers.get("if-none-match") === '"a"' ? new Response(null, { status: 304, headers: { etag: '"a"' } }) : new Response("the invite page", { headers: { etag: '"a"' } });
    },
  },
};

test("a pal invite opens the invite page", async () => {
  const first = await worker.fetch(invite(), env);
  assert.equal(first.status, 200);
  assert.equal(await first.text(), "the invite page");
});

test("a pal invite opened again answers 304, so the browser shows the page it kept, not a blank one", async () => {
  const again = await worker.fetch(invite({ "if-none-match": '"a"' }), env);
  assert.equal(again.status, 304);
  assert.match(again.headers.get("cache-control"), /must-revalidate/);
});
