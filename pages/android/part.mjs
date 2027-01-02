// Deals the presses out over several emulators, so each is done in minutes however many pages there are.
//   node pages/android/part.mjs count     how many parts there should be, as a list: [1,2,3]
//   node pages/android/part.mjs 2/3       the classes the second of three presses, as `am instrument -e class` takes them
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

// The most one part should press, in seconds. Starting the emulator comes on top.
const MOST = 240;
// What a class that isn't below counts as. A new page's press needs no line here: most take less than this.
const USUAL = 60;
// Seconds measured on GitHub's machines on 2 January 2027. They only keep the parts even, so they needn't be exact.
const TAKES = {
  WheelTest: 220, FrameTest: 110, HowItWentTest: 75, MeTest: 70, SettingsTest: 60, PalListTest: 60, LooTest: 40, ExportTest: 40,
  MeTooTest: 35, YourReviewTest: 45, LogBookTest: 27, FirstRunTest: 20, ToiletTest: 17, IdeasTest: 16, PoopingAskTest: 15,
};

/** Every class with a test in it, whatever its file is called, and about how long it takes. */
export function presses(folder) {
  return readdirSync(folder, { recursive: true })
    .filter((file) => file.endsWith(".java") && /@Test\b/.test(readFileSync(join(folder, file), "utf8")))
    .sort()
    .map((file) => {
      const name = file.slice(0, -".java".length).replaceAll("/", ".");
      return { name, seconds: TAKES[name.split(".").at(-1)] ?? USUAL };
    });
}

export const count = (all) => Math.ceil(all.reduce((sum, press) => sum + press.seconds, 0) / MOST);

/** The longest first, each to the part with the least to do. */
export function deal(all, parts) {
  const dealt = Array.from({ length: parts }, () => ({ seconds: 0, presses: [] }));
  for (const press of [...all].sort((a, b) => b.seconds - a.seconds)) {
    const least = dealt.reduce((a, b) => (b.seconds < a.seconds ? b : a));
    least.seconds += press.seconds;
    least.presses.push(press);
  }
  return dealt;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const all = presses(fileURLToPath(new URL("press/src/main/java", import.meta.url)));
  const [, part, parts] = /^(\d+)\/(\d+)$/.exec(process.argv[2] ?? "") ?? [];
  if (process.argv[2] === "count") console.log(JSON.stringify(Array.from({ length: count(all) }, (_, at) => at + 1)));
  // Given no class at all, Android would press every one.
  else if (+part >= 1 && +part <= +parts && +parts <= all.length) console.log(deal(all, +parts)[part - 1].presses.map(({ name }) => name).join(","));
  else {
    console.error(`Say count, or a part such as 2/3, of at most ${all.length}.`);
    process.exit(2);
  }
}
