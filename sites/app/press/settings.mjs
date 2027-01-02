export default async function ({ page, see, picture }) {
  const press = (name) => page.getByRole("button", { name, exact: true }).click();
  await page.goto("/settings");
  await see("Your log, your business");
  await picture();
  await press("Turn off reports");
  await page.getByRole("button", { name: "Turn on reports" }).waitFor();
  await page.reload();
  await page.getByRole("button", { name: "Turn on reports" }).waitFor();
  await press("Turn off backup");
  await see("Stop backing up?");
  await picture("question");
  await press("Cancel");
  await press("Turn off backup");
  await press("Stop");
  await page.getByRole("button", { name: "Turn on backup" }).waitFor();
  await press("Delete all log data");
  await press("Delete log");
  // It is on the page, and said to a screen reader too.
  await page.getByText("Your log is gone. Fresh start!").first().waitFor();
  await press("Set up “pooping?”");
  await see("Only on iPhone");
  await press("Back");
  await see("Your log, your business");
  // Signing out leads to signing in, which has a text field, so that waits for ouro-ui#7932.
  await press("Sign out");
  await see("Sign out?");
  await page.goto("/settings?show=sources");
  await see("Where our health facts come from");
  await see("USPSTF: colorectal cancer screening");
  await picture("sources");
}
