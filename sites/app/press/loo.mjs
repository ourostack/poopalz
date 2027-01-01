export default async function ({ page, see, picture }) {
  await page.clock.install({ time: 0 });
  await page.clock.pauseAt(1000);
  await page.goto("/loo");
  await page.getByRole("heading", { name: "Your loo", exact: true, level: 1 }).waitFor();
  await see("TRIPLE POOP!");
  await see("Maya and 2 others are in here with you");
  await see("Here: you, Maya, having a coffee one, Felix, Priya, phone away, and Maya's pal");
  await picture();
  await page.clock.runFor("00:05");
  await see("3 pooping, 1 watching");
  // What rained down has come to rest. A tap adds one, and a key does too.
  const throwing = page.getByRole("button", { name: "Chuck one", exact: true });
  const holds = (words) => page.locator("#loo-throwing-value", { hasText: new RegExp(`^${words}$`) }).waitFor({ state: "attached" });
  await page.clock.runFor("00:08");
  await holds("9 on the screen");
  await picture("company");
  // High up, where nothing lies that it could grab.
  await throwing.click({ position: { x: 100, y: 20 } });
  await holds("10 on the screen");
  await throwing.press("Enter");
  await holds("11 on the screen");
  await page.getByRole("button", { name: "Get one in the loo" }).press("Enter");
  await page.clock.runFor("00:03");
  await holds("11 on the screen, 1 in the loo");
  await see("1 in the loo");
  await picture("scored");
  await page.getByRole("button", { name: "Flush 🚽" }).click();
  await see("Flushed! 🚽");
  await see("Flushed!");
  await picture("flushed");
  await page.clock.runFor("00:02");
  await see("To all 2 pals");
  // Nobody else is in the one you get from Drop, as in today's picture.
  await page.clock.runFor("00:02");
  await page.getByRole("button", { name: "Send, with #good'ol", exact: true }).click();
  await see("Dropped! 💩");
  await page.clock.runFor("00:04");
  await picture("alone");
  await page.goto("/loo?people=12");
  await see("Here: you, Maya, having a coffee one, Felix, Priya, phone away, 4 of Felix's pals, Maya's pal, and 3 others");
  await see("Maya and 9 others are in here with you");
  const faces = page.locator('[data-ouro-screen-node="loo-here"]');
  await faces.getByText("+5", { exact: true }).waitFor();
  await picture("crowd");
  // A wider window has room for them all.
  await page.setViewportSize({ width: 700, height: 852 });
  await faces.getByText("+5", { exact: true }).waitFor({ state: "detached" });
}
