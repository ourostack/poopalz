import { test } from "node:test";
import assert from "node:assert/strict";
import com from "../src/index.js";
import org from "../../org/src/index.js";

const env = { ASSETS: { fetch: async () => new Response("page") } };

for (const [name, site, host] of [["poopalz.com", com, "poopalz.com"], ["poopalz.org", org, "poopalz.org"], ["www.poopalz.org", org, "www.poopalz.org"]]) {
  test(`${name} sends plain HTTP to the same address over HTTPS`, async () => {
    const moved = await site.fetch(new Request(`http://${host}/privacy?a=1`), env);
    assert.equal(moved.status, 301);
    assert.equal(moved.headers.get("location"), `https://${host}/privacy?a=1`);
    assert.equal(await (await site.fetch(new Request(`https://${host}/privacy`), env)).text(), "page");
  });
}

test("a local run over plain HTTP still answers", async () => {
  assert.equal((await org.fetch(new Request("http://localhost:8787/"), env)).status, 200);
});
