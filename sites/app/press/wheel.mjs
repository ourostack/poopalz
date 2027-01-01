export default async function ({ page, see, picture }) {
  const press = (name) => page.getByRole("button", { name, exact: true }).click();
  await page.goto("/drop");
  await see("To all 2 pals");
  await see("“💩 Sam dropped a good ol' poo. A classic.\u00a0💩”");
  await picture();
  const wheel = page.getByRole("slider", { name: "Poo wheel" });
  const box = await wheel.boundingBox();
  // A place on the ring, in degrees from the top.
  const at = (angle) => [box.x + box.width * (0.5 + 0.39 * Math.sin(angle * Math.PI / 180)), box.y + box.height * (0.5 - 0.39 * Math.cos(angle * Math.PI / 180))];
  const slice = 360 / 13;
  await page.mouse.click(...at(-5 * slice));
  await page.getByRole("button", { name: "Send, with #stanky" }).waitFor();
  await page.mouse.move(...at(0));
  await page.mouse.down();
  for (let step = 1; step <= 10; step++) await page.mouse.move(...at(-2 * slice * step / 10));
  await page.waitForTimeout(200);
  await page.mouse.up();
  await page.getByRole("button", { name: "Send, with #splash" }).waitFor();
  await wheel.press("ArrowLeft");
  await wheel.press("ArrowLeft");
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
  await press("Send, with #stanky");
  await see("The loo");
}
