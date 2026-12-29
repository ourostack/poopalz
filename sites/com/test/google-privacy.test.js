import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const root = new URL("../../../", import.meta.url);
const read = (path) => readFileSync(new URL(path, root), "utf8");

test("the privacy page explains what Google gets and why", () => {
  const page = read("sites/org/public/privacy/index.html");
  assert.match(page, /Google[\s\S]*Google sign-in[\s\S]*sign in to Poopalz/i);
  assert.match(page, /Android notifications[\s\S]*code for your phone[\s\S]*names[\s\S]*words[\s\S]*kind of poo[\s\S]*reaction/i);
});

test("both Google settings wait for the page and in-app notice", () => {
  const readme = read("api/README.md");
  assert.match(readme, /Before adding either `FCM_SERVICE_ACCOUNT` or `GOOGLE_CLIENT_ID`[\s\S]*privacy page[\s\S]*tell people in the app/i);
  const note = read("privacy-changes/google.md");
  assert.match(note, /^Nobody needs telling:.*before either setting.*told in the app/i);
});
