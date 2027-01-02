/** What the page keeps, by its key. */
export const kept = (page) => page.evaluate(async () => {
  const asked = (request) => new Promise((resolve, reject) => Object.assign(request, { onsuccess: () => resolve(request.result), onerror: () => reject(request.error) }));
  const database = await asked(indexedDB.open("ouro-app:poopalz"));
  const data = database.transaction("data").objectStore("data");
  const [keys, values] = await Promise.all([asked(data.getAllKeys()), asked(data.getAll())]);
  database.close();
  return Object.fromEntries(keys.map((key, place) => [key, values[place]]));
});

/** The button changes before the browser has kept the choice, and leaving the page then could lose it. */
export async function turnOffReports(page) {
  await page.getByRole("button", { name: "Turn off reports" }).click();
  await page.getByRole("button", { name: "Turn on reports" }).waitFor();
  for (let tries = 0; (await kept(page))["setting:poopalz.countingOff"] !== true; tries++) {
    if (tries === 100) throw new Error("It didn't keep that reports are off.");
    await page.waitForTimeout(100);
  }
}

// Poopalz is broken on purpose, and our server hears where the next time it opens, unless somebody turned that off.
export default async function ({ page, see, wrong }) {
  const sent = [], pages = /PagesWeb.*\.wasm/;
  await page.route("https://api.poopalz.com/v1/diagnostics", (route) => {
    if (route.request().method() === "POST") sent.push(route.request().postDataJSON());
    return route.fulfill({ status: 202, headers: { "access-control-allow-origin": "*", "access-control-allow-headers": "content-type" } });
  });
  const waiting = async () => Object.keys(await kept(page)).filter((key) => key.startsWith("crash:")).length;
  const until = async (what, holds) => {
    for (let tries = 0; !(await holds()); tries++) {
      if (tries === 100) throw new Error(`${what} didn't happen.`);
      await page.waitForTimeout(100);
    }
  };
  const breaks = async () => {
    await page.route(pages, (route) => route.fulfill({ contentType: "application/wasm", body: "broken" }));
    await page.goto("/");
    await see("Poopalz didn't load");
    if (!wrong.length) throw new Error("The console didn't say why.");
    wrong.length = 0;
    await page.unroute(pages);
  };

  await breaks();
  await until("Keeping a report", async () => (await waiting()) === 1);
  await page.getByRole("button", { name: "Try again" }).click();
  await until("Sending the report", () => sent.length === 1);
  console.log("The report:", JSON.stringify(sent[0]));
  if (sent[0].exceptionType !== "CompileError" || sent[0].platform !== "web") throw new Error("It's about something else.");
  await until("Deleting what was sent", async () => (await waiting()) === 0);

  await page.goto("/settings");
  await turnOffReports(page);
  await breaks();
  // Time to keep and send one, if it did.
  await page.waitForTimeout(2_000);
  await page.reload();
  await see("To all 2 pals");
  await page.waitForTimeout(2_000);
  if (sent.length !== 1 || (await waiting())) throw new Error("It kept or sent a report while that was off.");
}
