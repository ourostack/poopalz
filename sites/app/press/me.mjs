export default async function ({ page, see, picture }) {
  const press = (name) => page.getByRole("button", { name, exact: true }).click();
  await page.goto("/me");
  await see("@turd_ferguson");
  await see("💩 16");
  await picture();
  await see("You noted blood recently.");
  await page.getByRole("heading", { name: "Worth getting checked", exact: true }).evaluate((heading) => heading.scrollIntoView());
  await picture("flags");
  await page.getByText("The 45 Club").scrollIntoViewIfNeeded();
  await picture("end");
  // The log it opens is the one that is here.
  await press("Export my log");
  await see("16 drops, with any Bristol types and things you noticed. Made on this device; you choose where it goes.");
  await press("Back");
  await see("@turd_ferguson");
  await page.goto("/me?show=empty");
  await see("Drop your first one and your report starts here. It's private, and Poopalz can't read it.");
  await page.getByRole("button", { name: "Export my log", disabled: true }).waitFor();
  await picture("empty");
}
