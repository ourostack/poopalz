import assert from "node:assert/strict";
import test from "node:test";
import { codeReader } from "./walk-api.mjs";

test("finds each address's newest code, however the output is cut up", () => {
  const reader = codeReader();
  const email = (to, code) => `send_email binding called with MessageBuilder:\nFrom: "Poopalz" <support@poopalz.com>\nTo: ${to}\nSubject: ${code} is your Poopalz code\n\n`;
  const text = email("kim@example.com", "111111") + email("sam@example.com", "222222") + email("kim@example.com", "333333");
  for (const letter of text) reader.read(letter);
  assert.deepEqual([...reader.codes], [["kim@example.com", "333333"], ["sam@example.com", "222222"]]);
});

test("knows when a phone has registered for pushes", () => {
  const reader = codeReader();
  reader.read("[wrangler:info] POST /v1/devices 400 Bad Request (3ms)\n");
  assert.equal(reader.device, false);
  reader.read("[wrangler:info] POST /v1/devices 201 Created (6ms)\n");
  assert.equal(reader.device, true);
});
