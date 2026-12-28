#!/usr/bin/env node
// Draws an idea in pencil on the app's real page. See README.md.
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { check, prompt, read } from "./form.mjs";
import { readPages } from "./pages.mjs";
import { draw } from "./pencil.mjs";

const [what, dir, out, ...rest] = process.argv.slice(2);
const files = ["screen.png", "alone.png", "answer.json"];
if (what === "ask" && dir && !out) {
  process.stdout.write(prompt(fs.readFileSync(0, "utf8").trim(), readPages(dir)));
} else if (what === "draw" && dir && out && !rest.length) {
  clear();
  save(fs.readFileSync(0, "utf8"), readPages(dir));
} else if (what === "make" && dir && out && !rest.length) {
  clear();
  const pages = readPages(dir);
  const text = prompt(fs.readFileSync(0, "utf8").trim(), pages);
  const reply = askModel(text);
  const wrong = check(read(reply), pages);
  save(wrong.length ? askModel(`${text}\n\nYOUR LAST TRY\n${reply.slice(0, 20000)}\n\nIt can't be used:\n- ${wrong.join("\n- ")}\nReply with the whole form, put right.`) : reply, pages);
} else {
  console.error("idea-drawing.mjs make <pages> <out> < words\nidea-drawing.mjs ask <pages> < words\nidea-drawing.mjs draw <pages> <out> < form");
  process.exit(2);
}

// So a picture from last time is never taken for this one.
function clear() {
  for (const file of files) fs.rmSync(path.join(out, file), { force: true });
}

// An empty folder and no tools, so the words can't reach anything.
function askModel(text) {
  const empty = fs.mkdtempSync(path.join(os.tmpdir(), "idea-"));
  try {
    return execFileSync("copilot", ["-p", text, "--silent", "--available-tools", "none", "--disable-builtin-mcps", "--no-custom-instructions", "--model", process.env.IDEA_MODEL ?? "claude-opus-5.6"],
      { cwd: empty, encoding: "utf8", stdio: ["ignore", "pipe", "inherit"], timeout: 10 * 60 * 1000 });
  } finally {
    fs.rmSync(empty, { recursive: true });
  }
}

function save(reply, pages) {
  const form = read(reply);
  const wrong = check(form, pages);
  if (wrong.length) {
    console.error(`The form can't be used:\n- ${wrong.join("\n- ")}`);
    process.exit(1);
  }
  const answer = { answer: form.answer, line: form.line };
  fs.mkdirSync(out, { recursive: true });
  if (form.answer === "drawing") {
    const { screen, alone, at } = draw(form, pages[form.page]);
    fs.writeFileSync(path.join(out, "screen.png"), screen);
    fs.writeFileSync(path.join(out, "alone.png"), alone);
    Object.assign(answer, { page: form.page, says: form.says, at });
  }
  fs.writeFileSync(path.join(out, "answer.json"), JSON.stringify(answer, null, 2) + "\n");
  console.log(JSON.stringify(answer));
}
