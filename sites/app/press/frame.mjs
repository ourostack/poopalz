export default async function ({ page, see, picture }) {
  const press = (name) => page.getByRole("button", { name, exact: true }).click();
  await page.goto("/");
  await see("To all 2 pals");
  await picture();
  await press("Pick who gets it");
  await press("Maya");
  await press("Done");
  await see("To Maya");
  await page.getByRole("heading", { name: "Poopalz", level: 1 }).waitFor();
  await press("Feed");
  await page.getByRole("button", { name: "Feed, showing" }).waitFor();
  await page.getByRole("heading", { name: "The Toilet", level: 1 }).waitFor();
  await see("🙌 Maya");
  await picture("feed");
  await press("React 🙌");
  await see("🙌 You, Maya");
  await press("Drop");
  await see("To Maya");
  await press("Feed");
  await see("🙌 You, Maya");
  await page.goto("/toilet");
  await page.getByRole("button", { name: "Feed, showing" }).waitFor();
  await see("🙌 Maya");
}
