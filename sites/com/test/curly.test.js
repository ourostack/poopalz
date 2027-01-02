// Typed quotes are printed as curly ones in the built pages, except in what the app or the browser reads as is.
import { test } from "node:test";
import assert from "node:assert/strict";
import { curly } from "../../shared/curly.mjs";

test("quotes and apostrophes in a page's words are curled, across tags too", () => {
  assert.equal(curly(`<h1>you're</h1><p>It's "fine", (or "not"). <b>Pals</b>' good ol' "<a href="/x">poo</a>"</p>`), `<h1>you’re</h1><p>It’s “fine”, (or “not”). <b>Pals</b>’ good ol’ “<a href="/x">poo</a>”</p>`);
  assert.equal(curly(`<p>you&#39;re</p>\n<li>"Hi"</li>`), `<p>you’re</p>\n<li>“Hi”</li>`);
  assert.equal(curly(`<p>the '90s, a&nbsp;"b" and <img src="x">'s</p>`), `<p>the ’90s, a&nbsp;“b” and <img src="x">’s</p>`);
});

test("attributes, scripts, code, drawings and the app's notifications stay as they are", () => {
  for (const html of [`<img alt="a pal's phone">`, `<script>let a = "it's";</script>`, `<code>"x"</code>`, `<svg><title>pal's</title></svg>`, `<div class="notice"><b>x</b><div>y</div><span>Chef's kiss!</span></div>`, `<div id="n" class="notice new">a's</div>`, `<!-- don't -->`]) assert.equal(curly(html), html);
  assert.equal(curly(`<div class="notice">a's</div><p>b's</p>`), `<div class="notice">a's</div><p>b’s</p>`);
});
