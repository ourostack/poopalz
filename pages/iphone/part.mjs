// Deals the presses out over several Macs, so each is done in minutes however many pages there are.
//   node pages/iphone/part.mjs count     how many parts there should be, as a list: [1,2,3]
//   node pages/iphone/part.mjs 2/3       what the second of three presses, a line for each run of Xcode: <look> <file>/<test>...
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

// Seconds on a slow Mac, measured on GitHub's on 2027-01-02. Getting the phone and the app ready takes up to five minutes more.
const MOST = 290;
// Part 1 also runs the log's tests.
const LOG = 170;
// Xcode starts and installs the app for each run.
const START = 30;
// What moves by itself is pressed once more with Reduce Motion, and only then.
const STILL = ["WheelTests/testStandingStill"];
const LOOKS = ["light", "dark", "still-light"];

/**
 * Every press and about how long it takes. Presses in one look share a run of Xcode, and so an install. One is `alone` when it
 * answers iOS's question about notifications, which iOS asks once per install, or when its app doesn't start fresh by itself.
 */
export function presses(folder) {
  const all = [];
  for (const file of readdirSync(folder).filter((name) => name.endsWith(".swift")).sort()) {
    const words = readFileSync(join(folder, file), "utf8");
    const functions = [...words.matchAll(/^([ \t]*)(?:.*[ \t])?func (\w+)/gm)];
    functions.forEach(([, indent, name], at) => {
      if (!name.startsWith("test")) return;
      const test = `${file.slice(0, -".swift".length)}/${name}`;
      // Up to the next function that isn't inside this one.
      const next = functions.slice(at + 1).find((other) => other[1].length <= indent.length);
      const body = words.slice(functions[at].index, next?.index);
      const lines = body.split("\n").slice(1).filter((line) => line.trim().length > 1 && !line.trim().startsWith("//")).length;
      const alone = body.includes('"Allow"') || !words.includes("XCUIApplication.fresh()");
      for (const look of STILL.includes(test) ? ["still-light"] : ["light", "dark"]) all.push({ look, test, alone, seconds: Math.round(8 + 1.5 * lines) });
    });
  }
  for (const test of STILL) if (!all.some((press) => press.test === test)) throw new Error(`${test} is gone. Name its new place in STILL.`);
  return all;
}

/** What a press adds to a part that has these already. */
const adds = (press, presses) => press.seconds + (press.alone || !presses.some((other) => !other.alone && other.look === press.look) ? START : 0);

/** The longest first, each to the part that is done soonest with it. */
export function deal(all, parts) {
  const dealt = Array.from({ length: parts }, (_, at) => ({ seconds: at ? 0 : LOG, presses: [] }));
  for (const press of [...all].sort((a, b) => b.seconds - a.seconds)) {
    const after = (part) => part.seconds + adds(press, part.presses);
    const soonest = dealt.reduce((a, b) => (after(b) < after(a) ? b : a));
    soonest.seconds = after(soonest);
    soonest.presses.push(press);
  }
  // By look, so the phone changes its look once.
  for (const part of dealt) part.presses.sort((a, b) => LOOKS.indexOf(a.look) - LOOKS.indexOf(b.look));
  return dealt;
}

/** As few parts as keep each under MOST, or one for each press when a single press is longer than that. */
export function count(all) {
  let parts = 1;
  while (parts < all.length && Math.max(...deal(all, parts).map((part) => part.seconds)) > MOST) parts++;
  return parts;
}

/** What Xcode does in one go: a look and its tests. */
export function runs(presses) {
  const shared = LOOKS.map((look) => presses.filter((press) => press.look === look && !press.alone)).filter((run) => run.length);
  return [...shared, ...presses.filter((press) => press.alone).map((press) => [press])]
    .sort((a, b) => LOOKS.indexOf(a[0].look) - LOOKS.indexOf(b[0].look))
    .map((run) => [run[0].look, ...run.map((press) => press.test)].join(" "));
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const all = presses(fileURLToPath(new URL("Tests", import.meta.url)));
  const [, part, parts] = /^(\d+)\/(\d+)$/.exec(process.argv[2] ?? "") ?? [];
  if (process.argv[2] === "count") console.log(JSON.stringify(Array.from({ length: count(all) }, (_, at) => at + 1)));
  else if (+part >= 1 && +part <= +parts) for (const run of runs(deal(all, +parts)[part - 1].presses)) console.log(run);
  else {
    console.error("Say count, or a part such as 2/3.");
    process.exit(2);
  }
}
