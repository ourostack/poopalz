// Made-up people, and a server that lives in here.
export default async function ({ page, picture }) {
  // The line for screen readers says some of it too.
  const words = (text) => page.getByRole("main").getByText(text, { exact: true });
  const see = (text) => words(text).waitFor({ timeout: 20_000 });
  const noa = { id: "noa", name: "Noa", handle: "noaconstrictor" };
  const answers = {
    "GET /v1/invites/abc234": { from: noa },
    "POST /v1/signin/code": {},
    "POST /v1/signin": { proof: "made-up", foundBy: ["email"] },
    "GET /v1/handles/sampoole": { available: true },
    "POST /v1/accounts": { token: "made-up" },
    "POST /v1/pals": { pal: noa },
    "GET /v1/pals": { pals: [noa], requests: [], asked: [] },
  };
  const sent = {};
  await page.route("https://api.poopalz.com/**", (route) => {
    const request = route.request(), what = `${request.method()} ${new URL(request.url()).pathname}`;
    const headers = { "access-control-allow-origin": "*", "access-control-allow-headers": "authorization, content-type", "access-control-allow-methods": "GET, POST" };
    if (request.method() === "OPTIONS") return route.fulfill({ status: 204, headers });
    sent[what] = request.postData() && request.postDataJSON();
    // A handle on its way to the whole name is free too.
    const answer = answers[what] ?? (what.startsWith("GET /v1/handles/") ? { available: true } : undefined);
    return answer ? route.fulfill({ status: 200, headers, json: answer }) : route.abort();
  });
  const press = async (name) => {
    // A button that has just turned into another one does nothing for a second.
    await page.waitForTimeout(1200);
    await page.getByRole("button", { name, exact: true }).click();
  };

  await page.goto("/hello");
  await see("Because sharing is caring.");
  await picture();
  await page.getByLabel("Did a pal invite you?").fill("https://poopalz.com/p/abc234");
  await press("See who it is");
  await see("Noa (@noaconstrictor) wants to be your pal. You'll each know when the other one goes.");
  await picture("invited");
  await press("Say hi to Noa");
  await page.getByLabel("Phone number or email").fill("sam@example.com");
  await press("Email me a code");
  await see("We sent a code to sam@example.com.");
  await page.waitForTimeout(500);
  await page.keyboard.type("123456");
  await see("What should your pals call you?");
  await page.getByLabel("Name", { exact: true }).fill("Sam Poole");
  await see("@sampoole is yours if you want it");
  await picture("name");
  await press("That's me");
  await see("You and Noa are a duo!");
  await picture("duo");
  const joined = sent["POST /v1/accounts"], added = sent["POST /v1/pals"];
  if (joined?.name !== "Sam Poole" || joined.handle !== "sampoole" || joined.findable !== true) throw new Error(`made the account with ${JSON.stringify(joined)}`);
  if (added?.inviteCode !== "abc234") throw new Error(`added a pal with ${JSON.stringify(added)}`);
  await press("Let's go");
  await words("You and Noa are a duo!").waitFor({ state: "detached" });

  await page.goto("/hello?step=pal");
  await see("Who's your number two?");
  await page.getByRole("button", { name: "Be pals with Noa" }).waitFor();
  await picture("pal");
  await press("Type their handle or code");
  await page.getByLabel("Handle, code or link").fill("@maya");
  await press("Add pal");
  await see("You've asked");
  await picture("asked");
  await press("Start logging while you wait");
  await words("You've asked").waitFor({ state: "detached" });
}
