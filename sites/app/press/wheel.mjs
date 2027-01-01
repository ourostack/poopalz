export default async function ({ page, see, picture }) {
  const press = (name) => page.getByRole("button", { name, exact: true }).click();
  await page.goto("/drop");
  await see("To all 2 pals");
  await see("“💩 Sam dropped a good ol' poo. A classic.\u00a0💩”");
  await picture();
  await press("😷 Stanky");
  await see("“Bada-Bing, Bada-Boom, Sam has cleared the room 😷💩”");
  await press("🎲 Another line");
  await see("“🕯️ Sam needs a candle. Maybe two.\u00a0😷”");
  await press("Write your own");
  await page.getByLabel("Your own words").fill("Worth the wait");
  await press("Done writing");
  await see("“Worth the wait”");
  await press("Pick who gets it");
  await press("Maya");
  await see("To Maya");
  await picture("picking");
  await press("Done");
  await press("Send");
  await see("The loo");
}
