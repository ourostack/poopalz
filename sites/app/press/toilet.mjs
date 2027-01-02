export default async function ({ page, see, picture }) {
  await page.clock.install();
  await page.goto("/toilet");
  await see("dropped a stanky one · 6 minutes ago");
  await see("“Open a window. Open them all.”");
  await see("🙌 Maya");
  await picture();
  await page.getByRole("button", { name: "React 🙌" }).click();
  await see("🙌 You, Maya");
  await picture("reacted");
  await page.getByRole("button", { name: "Take back 🙌" }).click();
  await see("🙌 Maya");
  await page.clock.runFor("01:00");
  await see("dropped a stanky one · 7 minutes ago");
  await page.getByRole("button", { name: "React 🙌" }).click();
  await page.clock.runFor("01:00");
  await see("dropped a stanky one · 8 minutes ago");
  await see("🙌 You, Maya");
  await page.clock.fastForward("02:00:00");
  await see("dropped a stanky one · 2 hours ago");
  // "Me too!" has gone with the hour, so start again.
  if (await page.getByRole("button", { name: "Me too!" }).count()) throw new Error("Me too! outlived its hour");
  await page.goto("/toilet");
  await page.getByRole("button", { name: "Barge in on Felix" }).click();
  await page.getByRole("heading", { name: "Felix's loo" }).waitFor();
  await page.goto("/toilet");
  const meToo = page.getByRole("button", { name: "Me too!" }).first();
  await meToo.click();
  await page.getByRole("button", { name: "Never mind" }).click();
  await meToo.click();
  await page.getByRole("slider", { name: "Poo wheel" }).press("Enter");
  await page.clock.runFor("00:02");
  await page.getByRole("button", { name: "That's it, with #good'ol" }).click();
  await page.getByRole("button", { name: "Flush 🚽" }).waitFor();
}
