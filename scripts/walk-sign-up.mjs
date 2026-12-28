// Signs somebody up through the API of scripts/walk-api.mjs, the way the app does: ask for a code, type it, pick a name.
import { createHash, randomUUID } from "node:crypto";
import { setTimeout as sleep } from "node:timers/promises";

/** `api(method, path, body)` calls the walk's API, and `helper` is the port that hands out the codes it emails. */
export async function signUp(api, helper, name) {
  if (!helper) throw new Error("OURO_BACKEND_PORT isn't set, so there's nowhere to read the sign-in code. Run this through scripts/two-phones.py.");
  const [to, verifier] = [`${name.toLowerCase()}.script@example.com`, randomUUID()];
  await api("POST", "/v1/signin/code", { to, challenge: createHash("sha256").update(verifier).digest("hex") });
  let code;
  for (const end = Date.now() + 30_000; !code; await sleep(250)) {
    if (Date.now() > end) throw new Error(`No sign-in code came for ${name}.`);
    const res = await fetch(`http://127.0.0.1:${helper}/code?to=${encodeURIComponent(to)}`, { signal: AbortSignal.timeout(10_000) });
    const text = await res.text();
    if (res.ok) code = text;
  }
  const { proof } = await api("POST", "/v1/signin", { code, verifier });
  return api("POST", "/v1/accounts", { name, proof });
}
