// First run in a browser tab on an iPhone, which has no pings to ask for until Poopalz is on the Home Screen.
export default async function ({ page, picture, see }) {
  await page.addInitScript(() => {
    delete window.Notification;
    Object.defineProperty(navigator, "standalone", { value: false });
  });
  const beADuo = async () => {
    await page.goto("/hello?step=pal");
    await page.getByRole("button", { name: "Be pals with Noa", exact: true }).click();
    await page.getByRole("heading", { name: "You and Noa are a duo!", exact: true }).waitFor();
  };
  await beADuo();
  await see("Want to know when Noa drops one?");
  await page.getByText("Add to Home Screen").waitFor();
  await picture("duo");
  // A button that has just come does nothing for a second.
  await page.waitForTimeout(1200);
  await page.getByRole("button", { name: "Got it", exact: true }).click();
  await page.getByRole("heading", { name: "You and Noa are a duo!", exact: true }).waitFor({ state: "detached" });

  // Said once.
  await beADuo();
  await see("Let's go");
}
