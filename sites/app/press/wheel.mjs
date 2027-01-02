// Writing your own words isn't pressed here: the web draws no text field until ourostack/ouro-ui#7932.
export default async function ({ page, see, picture }) {
  // A browser with nobody at it says no by itself, so somebody who hasn't been asked, and then says yes, stands in.
  await page.addInitScript(() => {
    let said = "default";
    window.Notification = { get permission() { return said; }, requestPermission: async () => { window.asked = navigator.userActivation.isActive; return said = "granted"; } };
  });
  const press = (name) => page.getByRole("button", { name, exact: true }).click();
  // To somebody who has never dropped one, he says who he is.
  await page.goto("/drop?first=yes");
  await see("Hi, Sam! I’m your poo. Give me a spin.");
  // A pal who has just been drops in, and he tells you.
  await page.goto("/drop?visit=yes");
  await page.getByRole("button", { name: /^Your poo, with Felix’s #stanky, from \d+ minutes ago/ }).waitFor();
  await page.waitForTimeout(2500);
  await picture("visit");
  await page.goto("/drop");
  await see("To all 2 pals");
  await see("“💩 Sam dropped a good ol' poo. A classic.\u00a0💩”");
  await picture();
  // He says something back to a poke, and is still there after being pulled about.
  const poo = page.getByRole("button", { name: /^Your poo/ });
  const him = await poo.boundingBox(), middle = [him.x + him.width / 2, him.y + him.height / 2];
  await page.mouse.click(...middle);
  await page.waitForTimeout(600);
  await picture("poked");
  await page.mouse.move(...middle);
  await page.mouse.down();
  for (let step = 1; step <= 10; step++) await page.mouse.move(middle[0] + him.width * 0.03 * step, middle[1]);
  await page.mouse.up();
  await poo.waitFor();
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
  const send = await page.getByRole("button", { name: /^Send, with / }).boundingBox();
  await page.mouse.move(send.x + send.width / 2, send.y + send.height / 2);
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
  const button = (name) => page.getByRole("button", { name, exact: true });
  for (const [one, other] of [[page.getByText("To all 2 pals", { exact: true }), button("Pick who gets it")], [button("🎲 Another line"), button("Write your own")]]) {
    if (Math.abs(await middleOf(one) - await middleOf(other)) > 4) throw new Error(`Not side by side: ${one} and ${other}`);
  }
  await press("Pick who gets it");
  await press("Maya");
  await see("To Maya");
  await page.waitForTimeout(1200);
  await picture("picking");
  await press("Done");
  await press("Send, with #stanky");
  const flush = async () => {
    await press("Flush 🚽");
    await see("Want to know when your pals poo?");
    await see("Quick question, just down there. No ads. Ever.");
  };
  const down = () => page.evaluate(() => window.scrollTo(0, document.documentElement.scrollHeight));
  await flush();
  await down();
  await picture("pings");
  await press("Not now");
  await see("Lovely. Where were we?");
  await page.getByText("How was the one").waitFor();
  // Its first taps are taken for ones meant for the loo.
  await page.waitForTimeout(1000);
  await press("Send, with #stanky");
  await flush();
  await press("Yes, ping me");
  await page.waitForFunction(() => window.asked === true);
  await page.getByText("How was the one").waitFor();
  // With no signal it says so in the loo, and then on the page for as long as it waits.
  await page.goto("/drop?kind=stanky&signal=none");
  await see("Offline: drops still go in your private log.");
  await press("Send, with #stanky");
  // A screen reader is told the same, so it's there twice.
  await page.getByText("Will tell your pals when you're back online with Poopalz open.").first().waitFor();
  await picture("no-signal-loo");
  await press("Flush 🚽");
  await see("1 drop waiting to tell your pals");
  await down();
  await picture("no-signal");
  await page.goto("/drop?kind=stanky&idea=yours");
  await page.getByRole("button", { name: "Send, with #stanky" }).waitFor();
  await see("Your idea: a poo with a little hat");
  await down();
  await picture("idea");
  await page.emulateMedia({ reducedMotion: "reduce" });
  await page.goto("/drop");
  await see("To all 2 pals");
  await poo.waitFor();
  await page.waitForTimeout(600);
  await picture("still");
}
