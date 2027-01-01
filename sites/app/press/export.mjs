import { readFile } from "node:fs/promises";

export default async function ({ page, see, picture }) {
  await page.goto("/export");
  await see("For your doctor");
  await see("7 drops, with any Bristol types and things you noticed. Made on this device; you choose where it goes.");
  await picture();
  const download = async (button) => {
    const [file] = await Promise.all([page.waitForEvent("download"), page.getByRole("button", { name: button }).click()]);
    await page.getByRole("button", { name: button, disabled: false }).waitFor();
    if (await page.getByText("That didn’t work. Try again.").count()) throw new Error(`${button} worked, and the page said it didn't.`);
    return { name: file.suggestedFilename(), bytes: await readFile(await file.path()) };
  };
  const pdf = await download("Share PDF");
  if (pdf.name !== "Poopalz gut log.pdf" || !pdf.bytes.subarray(0, 5).equals(Buffer.from("%PDF-"))) throw new Error(`The report was ${pdf.name}.`);
  const csv = await download("Share spreadsheet (CSV)");
  const rows = csv.bytes.toString().trim().split("\n");
  if (csv.name !== "Poopalz gut log.csv" || rows.length !== 8 || !/^\d{4}-\d\d-\d\d,\d\d:\d\d,Good ol',4,middle,,$/.test(rows.at(-1))) throw new Error(`The spreadsheet was ${csv.name}: ${rows.at(-1)}`);
  // A browser that can't make the file.
  await page.evaluate(() => { URL.createObjectURL = () => { throw new Error("full"); }; });
  await page.getByRole("button", { name: "Share PDF" }).click();
  await see("That didn’t work. Try again.");
  await page.getByRole("button", { name: "Back" }).click();
  await page.getByText("For your doctor").waitFor({ state: "detached" });
}
