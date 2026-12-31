export default async function ({ page, see, picture }) {
  await page.clock.install();
  await page.goto("/pals");
  await see("Someone wants in");
  await see("Felix 🔥 4");
  await see("Invite sent 3 minutes ago");
  await page.setViewportSize({ width: 393, height: 1500 });
  await picture();
  await page.getByRole("button", { name: "Be pals" }).click();
  await see("Your pals (3)");
  await page.getByRole("button", { name: "Add", exact: true }).click();
  await see("On Poopalz, hasn't said yes yet");
  await picture("asked");
  await page.clock.runFor("01:00");
  await see("Invite sent 4 minutes ago");
}
