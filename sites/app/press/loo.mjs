export default async function ({ page, see, picture }) {
  await page.clock.install({ time: 0 });
  await page.clock.pauseAt(1000);
  await page.goto("/loo");
  await see("TRIPLE POOP!");
  await see("Maya and 2 others are in here with you");
  await see("☕️ Maya");
  await picture();
  await page.clock.runFor("00:05");
  await see("3 pooping, 1 watching");
  await picture("company");
  await page.getByRole("button", { name: "Flush 🚽" }).click();
  await see("Flushed! 🚽");
  await see("Flushed!");
  await picture("flushed");
  await page.clock.runFor("00:02");
  await see("🙌 Maya");
}
