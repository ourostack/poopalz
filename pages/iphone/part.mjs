// Deals the presses out over several Macs, so each is done in minutes however many pages there are.
//   node pages/iphone/part.mjs count     how many parts there should be, as a list: [1,2,3]
//   node pages/iphone/part.mjs 2/3       what the second of three presses, one a line: <look> <file>/<test>
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

// The most one part should press, in seconds on a good Mac. Getting the phone and the app ready comes on top.
const MOST = 300;
// Part 1 also runs the log's tests.
const LOG = 30;
// What moves by itself is pressed once more with Reduce Motion, and only then.
const STILL = ["WheelTests/testStandingStill"];

/** Every press and about how long it takes. Measured on two Macs, a test took 12 seconds and one more for each line in it. */
export function presses(folder) {
  const all = [];
  for (const file of readdirSync(folder).filter((name) => name.endsWith(".swift")).sort()) {
    // From one test's name to the next function, so one that's written another way may be timed wrong but is never left out.
    const [, ...functions] = readFileSync(join(folder, file), "utf8").split(/\bfunc (?=\w)/);
    for (const body of functions) {
      const name = /^test\w*/.exec(body)?.[0];
      if (!name) continue;
      const test = `${file.slice(0, -".swift".length)}/${name}`;
      const seconds = 12 + body.split("\n").slice(1).filter((line) => line.trim().length > 1 && !line.trim().startsWith("//")).length;
      for (const look of STILL.includes(test) ? ["still-light"] : ["light", "dark"]) all.push({ look, test, seconds });
    }
  }
  for (const test of STILL) if (!all.some((press) => press.test === test)) throw new Error(`${test} is gone. Name its new place in STILL.`);
  return all;
}

export const count = (all) => Math.ceil((LOG + all.reduce((sum, press) => sum + press.seconds, 0)) / MOST);

/** The longest first, each to the part with the least to do. */
export function deal(all, parts) {
  const dealt = Array.from({ length: parts }, (_, at) => ({ seconds: at ? 0 : LOG, presses: [] }));
  for (const press of [...all].sort((a, b) => b.seconds - a.seconds)) {
    const least = dealt.reduce((a, b) => (b.seconds < a.seconds ? b : a));
    least.seconds += press.seconds;
    least.presses.push(press);
  }
  // By look, so the phone changes its look once.
  const looks = ["light", "dark", "still-light"];
  for (const part of dealt) part.presses.sort((a, b) => looks.indexOf(a.look) - looks.indexOf(b.look));
  return dealt;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const all = presses(fileURLToPath(new URL("Tests", import.meta.url)));
  const [, part, parts] = /^(\d+)\/(\d+)$/.exec(process.argv[2] ?? "") ?? [];
  if (process.argv[2] === "count") console.log(JSON.stringify(Array.from({ length: count(all) }, (_, at) => at + 1)));
  else if (+part >= 1 && +part <= +parts) for (const { look, test } of deal(all, +parts)[part - 1].presses) console.log(`${look} ${test}`);
  else {
    console.error("Say count, or a part such as 2/3.");
    process.exit(2);
  }
}
