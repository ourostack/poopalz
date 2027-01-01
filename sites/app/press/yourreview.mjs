import { readFile } from "node:fs/promises";

export default async function ({ page, see, picture }) {
  // What a phone's browser would be handed.
  await page.addInitScript(() => {
    navigator.canShare = ({ files }) => files?.[0]?.type === "image/png" && !window.hasNoShare;
    navigator.share = async ({ files, title }) => { window.shared = [title, files[0].name]; window.sharedBytes = new Uint8Array(await files[0].arrayBuffer()).join(); };
  });
  await page.goto("/review");
  await see("Your 2026");
  const cards = page.getByRole("group", { name: "Your 2026, in cards" }), share = page.getByRole("button", { name: "Share this one" });
  const shows = async (title) => {
    await page.waitForFunction((title) => document.querySelector("[aria-current]")?.getAttribute("aria-label") === title, title);
    await page.waitForTimeout(500);
  };
  await shows("42 poos");
  await share.click();
  const shared = await page.evaluate(() => window.shared);
  if (shared?.join() !== "My 2026 on Poopalz,My 2026 on Poopalz.png") throw new Error(`shared ${shared}`);
  await picture();

  // A finger's swipe, which the browser scrolls with. Chrome's own `synthesizeScrollGesture` moves nothing on Linux.
  const box = await cards.boundingBox(), touch = await page.context().newCDPSession(page);
  const finger = (type, ...at) => touch.send("Input.dispatchTouchEvent", { type, touchPoints: at.map((x) => ({ x: box.x + box.width * x, y: box.y + box.height / 2 })) });
  await touch.send("Emulation.setTouchEmulationEnabled", { enabled: true });
  await finger("touchStart", 0.8);
  for (let step = 1; step <= 10; step++) await finger("touchMove", 0.8 - step * 0.07);
  await finger("touchEnd");
  await shows("Stanky");
  await picture("kind");

  // The first picture was made while the page's font was still coming, and has to be the same as one made since.
  const first = await page.evaluate(() => { const first = window.sharedBytes; window.sharedBytes = null; return first; });
  await cards.press("ArrowLeft");
  await shows("42 poos");
  await share.click();
  await page.waitForFunction(() => window.sharedBytes);
  if (first !== (await page.evaluate(() => window.sharedBytes))) throw new Error("the first picture was made without the page's font");
  await cards.press("ArrowRight");
  await shows("Stanky");

  // Keys, then a browser with no share sheet, which saves the picture.
  await cards.press("ArrowRight");
  await shows("8:00\u00a0AM");
  await cards.press("ArrowRight");
  await shows("9 days running");
  await page.evaluate(() => { window.hasNoShare = true; });
  const [saved] = await Promise.all([page.waitForEvent("download"), share.click()]);
  const bytes = await readFile(await saved.path());
  if (saved.suggestedFilename() !== "My 2026 on Poopalz.png" || bytes.readUInt32BE(16) !== 1080 || bytes.readUInt32BE(20) !== 1350) throw new Error(`saved ${saved.suggestedFilename()}`);
  const look = await page.evaluate(() => (matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light"));
  await saved.saveAs(`pictures/yourreview-${look}-shared.png`);

  await page.getByRole("button", { name: "3 places" }).click();
  await shows("3 places");
  await see("This one stays private.");
  await see("343\u00a0km from there: 3 poos");
  if (await share.count()) throw new Error("where you went can be shared");
  await picture("places");
  await page.getByRole("button", { name: "Close" }).click();
  // Drop, which the app starts with.
  await see("To all 2 pals");
}
