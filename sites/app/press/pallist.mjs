export default async function ({ page, see, picture }) {
  const press = (name) => page.getByRole("button", { name, exact: true }).click();
  // News is on the page and, for a screen reader, beside it.
  const hear = (words) => page.getByText(words, { exact: true }).first().waitFor({ timeout: 20_000 });
  await page.clock.install();
  await page.goto("/pals");
  await see("2 people want in");
  await see("Felix 🔥 4");
  await see("Invite sent 3 minutes ago");
  await page.setViewportSize({ width: 393, height: 2400 });
  await picture();
  await press("Not now, Kim");
  await see("Someone wants in");
  await press("Be pals with Noa");
  await see("Your pals (3)");
  await press("Add Lee");
  await hear("Asked! You'll be pals when Lee says yes.");
  await see("On Poopalz, hasn't said yes yet");
  await picture("asked");
  await page.clock.runFor("01:00");
  await see("Invite sent 4 minutes ago");

  await page.setViewportSize({ width: 393, height: 852 });
  await press("More about Felix");
  await press("Remove Felix");
  await hear("Remove Felix?");
  await picture("question");
  await press("Remove");
  await hear("Felix is gone");
  await see("Your pals (2)");

  await press("Add a pal");
  const field = page.getByRole("textbox", { name: "Handle, code or link" });
  await field.fill("nobody");
  await field.press("Enter");
  await hear("Nobody has that handle.");
  await picture("adding");
  await field.fill("gustotal");
  await press("Add pal");
  await hear("Asked! You'll be pals when they say yes.");
  await see("Gus");

  await page.goto("/pals?invite=zoe4you");
  await hear("Zoe (@zoeology) sent you their link. You'll each know when the other one goes.");
  await picture("invited");
  await press("Add pal, Zoe");
  await hear("Zoe is your pal now 🙌");
}
