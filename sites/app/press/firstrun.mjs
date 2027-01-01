// The steps before this one, and adding a pal by handle, have a text field, which waits for ouro-ui#7932.
export default async function ({ page, picture }) {
  // The line for screen readers says some of it too.
  const words = (text) => page.getByRole("main").getByText(text, { exact: true });
  const see = (text) => words(text).waitFor({ timeout: 20_000 });
  const press = async (name) => {
    // A button that has just turned into another one does nothing for a second.
    await page.waitForTimeout(1200);
    await page.getByRole("button", { name, exact: true }).click();
  };

  // Made-up people, so nobody signs in to the real server.
  await page.goto("/hello?step=pal");
  await see("Who's your number two?");
  await see("Noa invited you");
  await picture("pal");
  await press("Be pals with Noa");
  await see("You and Noa are a duo!");
  await picture("duo");
  await press("Let's go");
  await words("You and Noa are a duo!").waitFor({ state: "detached" });
}
