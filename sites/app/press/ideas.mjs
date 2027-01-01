export default async function ({ page, see, picture }) {
  await page.goto("/ideas");
  await page.getByRole("heading", { name: "Got an idea?", level: 1 }).waitFor();
  await see("The idea board isn’t here yet. It’s in Poopalz on iPhone, under Me.");
  await picture();
  await page.getByRole("button", { name: "Back", exact: true }).click();
  await page.getByRole("heading", { name: "Got an idea?" }).waitFor({ state: "detached" });
}
