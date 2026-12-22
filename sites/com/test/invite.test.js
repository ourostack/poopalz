import { test } from "node:test";
import assert from "node:assert/strict";
import { cardLines } from "../src/invite-words.js";
import { inviter } from "../src/invite.js";

test("the card uses the name, or the handle when its font can't draw the name", () => {
  assert.equal(cardLines({ name: "Zoë 💩", handle: "zoe" })[0], "Zoë saved you a seat");
  assert.equal(cardLines({ name: "さくら", handle: "sakura" })[0], "@sakura saved you a seat");
  assert.equal(cardLines({ name: "💩", handle: "poo" })[0], "@poo saved you a seat");
});

test("no such code is a broken invite; a database that doesn't answer isn't", async () => {
  const db = (first) => ({ DB: { prepare: () => ({ bind: () => ({ first }) }) } });
  assert.equal(await inviter("k7qp2xwm", db(async () => null)), null);
  assert.equal(await inviter("a b", {}), null);
  assert.equal(await inviter("k7qp2xwm", db(async () => { throw new Error("down"); })), undefined);
});
