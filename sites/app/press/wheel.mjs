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
  // A press that began while it was going round only stops it, however long it's held.
  // Each event says when it happened, because on a slow machine the finger would seem to rest before it lifts.
  const browser = await page.context().newCDPSession(page), began = Date.now() / 1000;
  const mouse = (type, angle, after) => {
    const [x, y] = at(angle);
    return browser.send("Input.dispatchMouseEvent", { type, x, y, button: "left", buttons: type === "mouseReleased" ? 0 : 1, clickCount: 1, timestamp: began + after });
  };
  await mouse("mousePressed", 0, 0);
  for (let step = 1; step <= 6; step++) await mouse("mouseMoved", -14 * step, step * 0.016);
  await mouse("mouseReleased", -84, 0.1);
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  await page.mouse.down();
  await page.waitForTimeout(3000);
  await page.mouse.up();
  await page.waitForTimeout(500);
  await see("To all 2 pals");
  await page.goto("/drop");
  await see("To all 2 pals");
  await page.mouse.click(...at(-5 * slice));
  await page.getByRole("button", { name: "Send, with #stanky" }).waitFor();
  // Its name shows before it has come to rest.
  await page.waitForTimeout(1200);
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
  const middleOf = async (part) => { const box = await part.boundingBox(); return box.y + box.height / 2; };
  const [another, write] = ["🎲 Another line", "Write your own"].map((name) => page.getByRole("button", { name, exact: true }));
  if (Math.abs(await middleOf(another) - await middleOf(write)) > 4) throw new Error("Another line and Write your own aren't side by side");
  await press("Pick who gets it");
  await press("Maya");
  await see("To Maya");
  await page.waitForTimeout(1200);
  await picture("picking");
  await press("Done");
  await press("Send, with #stanky");
  await page.getByRole("button", { name: "Flush 🚽" }).waitFor();
  await page.goto("/drop?kind=stanky");
  await page.getByRole("button", { name: "Send, with #stanky" }).waitFor();
  // The disc under the middle button is cream in dark too, so its ring can't be the page's.
  await wheel.press("Tab");
  const middle = page.getByRole("button", { name: "Send, with #stanky" });
  const ring = await middle.locator("path").evaluate((path) => [path.closest("button") === document.activeElement, getComputedStyle(path).stroke].join(" "));
  if (ring !== "true rgb(113, 66, 29)") throw new Error(`The wheel's middle button has no brown ring when a keyboard is on it: ${ring}`);
}
