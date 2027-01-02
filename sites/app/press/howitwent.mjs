export default async function ({ page, see, picture }) {
  const button = (name) => page.getByRole("button", { name, exact: true });
  const press = (name) => button(name).click();
  await page.goto("/how");
  await see("How'd it go?");
  await picture();
  await press("Type 4: Smooth and soft, like a snake");
  await see("Type 4: smooth and soft, like a snake");
  if ((await button("Type 4: Smooth and soft, like a snake").getAttribute("aria-pressed")) !== "true") throw new Error("the shape doesn't say it's picked");
  // A second tap takes it off.
  await press("Type 4: Smooth and soft, like a snake");
  await see("1 is hard, 4 is smooth, 7 is watery. Tap the closest.");
  await press("Type 4: Smooth and soft, like a snake");
  await press("Blood");
  await button("✓ Blood").waitFor();
  await press("☕️ Coffee");
  await button("✓ ☕️ Coffee").waitFor();
  await picture("picked");
  await press("🥣 Pick who…");
  await see("Who can see this one?");
  if (!(await button("Show them").isDisabled())) throw new Error("it could show nobody");
  await press("Felix (@felix)");
  await button("✓ Felix (@felix)").waitFor();
  await picture("bowl");
  await press("Show them");
  await button("🥣 Shown to Felix").waitFor();
  await see("Felix can see what you tapped, and any changes, in the feed. Never your picture or what you typed.");
  await press("Delete this poo");
  await see("Delete this poo?");
  await button("Keep it").scrollIntoViewIfNeeded();
  await picture("deleting");
  await press("Keep it");
  await button("Delete this poo").waitFor();
  await press("Take it back");
  await button("🥣 Show Felix").waitFor();
}
