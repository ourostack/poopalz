export default async function ({ page, see, picture }) {
  const press = (name) => page.getByRole("button", { name, exact: true }).click();
  await page.goto("/drop");
  await press("One brewing? Warn them\u00a0🚨");
  // A button that has just turned into another one does nothing for a second.
  await page.waitForTimeout(1200);
  await press("It's happening!");
  await see("What is it?");
  const wheel = page.getByRole("slider", { name: "Poo wheel" }), middle = page.getByRole("button", { name: "Pick one" });
  const box = await wheel.boundingBox();
  // A place on the ring, in slices from the top.
  const tap = (slices) => page.mouse.click(box.x + box.width * (0.5 + 0.39 * Math.sin(slices * 2 * Math.PI / 13)), box.y + box.height * (0.5 - 0.39 * Math.cos(slices * 2 * Math.PI / 13)));
  await page.mouse.click(box.x + box.width * 0.45, box.y + box.height * 0.55);
  await page.waitForTimeout(500);
  if (!(await middle.isDisabled())) throw new Error("a tap on the middle picked something");
  await picture();
  // The one it's on already is a pick too, by finger and by key.
  await tap(0);
  await page.getByRole("button", { name: "That's it, with #good'ol" }).waitFor();
  await press("Never mind");
  await press("It's happening!");
  await middle.waitFor();
  await wheel.press("Enter");
  await page.getByRole("button", { name: "That's it, with #good'ol" }).waitFor();
  await tap(-5);
  await page.getByRole("button", { name: "That's it, with #stanky" }).waitFor();
  await page.waitForTimeout(1200);
  await picture("picked");
  await press("That's it, with #stanky");
  await page.getByRole("button", { name: "Flush 🚽" }).waitFor();
}
