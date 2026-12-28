#!/usr/bin/env node
// Draws an idea in pencil on the app's real page. See README.md.
import fs from "node:fs";
import path from "node:path";
import { check, prompt } from "./form.mjs";
import { readPages } from "./pages.mjs";
import { draw } from "./pencil.mjs";

const [what, dir, ...rest] = process.argv.slice(2);
if (what === "ask" && dir && rest.length === 0) {
  process.stdout.write(prompt(fs.readFileSync(0, "utf8").trim(), readPages(dir)));
} else if (what === "draw" && dir && rest.length === 1) {
  const pages = readPages(dir);
  const reply = fs.readFileSync(0, "utf8");
  let form;
  try {
    form = JSON.parse(reply.trim().replace(/^```(?:json)?\n([\s\S]*)\n```$/, "$1"));
  } catch {
    fail(["it isn't JSON"]);
  }
  const wrong = check(form, pages);
  if (wrong.length) fail(wrong);
  const out = { answer: form.answer, line: form.line };
  fs.mkdirSync(rest[0], { recursive: true });
  if (form.answer === "drawing") {
    const { screen, alone, at } = draw(form, pages[form.page]);
    fs.writeFileSync(path.join(rest[0], "screen.png"), screen);
    fs.writeFileSync(path.join(rest[0], "alone.png"), alone);
    Object.assign(out, { page: form.page, says: form.says, at });
  }
  fs.writeFileSync(path.join(rest[0], "answer.json"), JSON.stringify(out, null, 2) + "\n");
  console.log(JSON.stringify(out));
} else {
  console.error("idea-drawing.mjs ask <pages> < words   or   idea-drawing.mjs draw <pages> <out> < form");
  process.exit(2);
}

function fail(wrong) {
  console.error(`The form can't be used:\n- ${wrong.join("\n- ")}`);
  process.exit(1);
}
