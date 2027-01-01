export default async function ({ page, see, picture }) {
  await page.goto("/pooping");
  await see("pooping?");
  await see("Only on iPhone");
  await see("Here, Poopalz can’t do that without seeing which apps you use, so it doesn’t ask.");
  await picture();
  await page.getByRole("button", { name: "Back" }).click();
  await page.getByText("Only on iPhone").waitFor({ state: "detached" });
}
