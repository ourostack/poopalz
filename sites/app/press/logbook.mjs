export default async function ({ page, see, picture }) {
  const button = (name) => page.getByRole("button", { name, exact: true });
  await page.goto("/log");
  await see("Your log");
  await see("Spicy");
  await picture();
  await button("Add one from earlier").click();
  await see("When was it?");
  await picture("earlier");
  await button("Day before").click();
  await button("Show my pals: yes").click();
  await see("It stays in your private log.");
  const wheel = page.getByRole("slider", { name: "Poo wheel" });
  await wheel.scrollIntoViewIfNeeded();
  const box = await wheel.boundingBox();
  // Five places round the ring, which has 13.
  const angle = -5 * 2 * Math.PI / 13;
  await page.mouse.click(box.x + box.width * (0.5 + 0.39 * Math.sin(angle)), box.y + box.height * (0.5 - 0.39 * Math.cos(angle)));
  await page.getByRole("button", { name: "Add it, with #stanky" }).waitFor();
  await page.waitForTimeout(1200);
  await picture("picked");
  await button("Add it, with #stanky").click();
  await page.getByText(/^Added to /).first().waitFor();
  await see("Stanky");
  await page.waitForTimeout(500);
  await picture("added");
  const stanky = page.getByRole("button", { name: /^Stanky/ });
  await stanky.click();
  await page.getByText("Your log", { exact: true }).waitFor({ state: "hidden" });
  await see("When was it?");
  await button("Change the time").click();
  await button("Day before").click();
  await page.getByText(/day, \d+:\d\d|, \w{3} \d+, \d+:\d\d/).first().waitFor();
  await picture("time");
  await button("Done").click();
  // Coming back puts focus on the poo they opened.
  await stanky.and(page.locator(":focus")).waitFor();
}
