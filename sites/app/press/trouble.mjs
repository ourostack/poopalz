// The page somebody gets when Poopalz can't run, or didn't arrive.
export default async function ({ page, see, picture, wrong }) {
  const pages = /PagesWeb.*\.wasm/;
  await page.route(pages, (route) => route.abort());
  await page.goto("/toilet");
  await see("Poopalz didn't load");
  await picture("offline");
  if (!wrong.length) throw new Error("The console didn't say why.");
  wrong.length = 0;
  await page.unroute(pages);
  await page.getByRole("button", { name: "Try again" }).click();
  await see("dropped a stanky one · 6 minutes ago");

  await page.addInitScript(() => delete globalThis.WebAssembly);
  await page.reload();
  await see("This browser can't open Poopalz");
  await picture("no-webassembly");
  await page.route("https://poopalz.com/get", (route) => route.fulfill({ body: "The iPhone app" }));
  await page.getByRole("button", { name: "Get the iPhone app" }).click();
  await see("The iPhone app");
}
