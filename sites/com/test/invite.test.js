import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import worker from "../src/index.js";

// A pal invite opened a second time was a blank page: the browser asks "has it changed?", and the answer to that has no
// body. So the page is asked for afresh, and every opening gets its words.
const real = globalThis.fetch;
beforeEach(() => { globalThis.fetch = async () => Response.json({ results: [] }); });
afterEach(() => { globalThis.fetch = real; });

const env = {
  ASSETS: {
    fetch: async (request) => {
      assert.equal(new URL(request.url).pathname, "/p");
      return request.headers.get("if-none-match") ? new Response(null, { status: 304 }) : new Response("the invite page", { headers: { etag: '"a"' } });
    },
  },
};

for (const [when, headers] of [["first", {}], ["second", { "if-none-match": '"a"' }]]) {
  test(`a pal invite opened a ${when} time shows the invite page`, async () => {
    const page = await worker.fetch(new Request("https://poopalz.com/p/k7qp2xwm", { headers }), env);
    assert.equal(page.status, 200);
    assert.equal(await page.text(), "the invite page");
  });
}
