import { describe, expect, it, vi } from "vitest";
import { canText, createSignIn, hashCode, newSecret, readContact, reportTextUsed, signInEmail, textCode } from "../src/contact";
import { sha256Hex } from "../src/http";

describe("one field for a phone number or an email", () => {
  it.each([
    ["  Sam@Example.CO.UK ", "email", "sam@example.co.uk"],
    ["1555@example.com", "email", "1555@example.com"],
    ["(555) 201-0123", "phone", "+15552010123"],
    ["555.201.0123", "phone", "+15552010123"],
    ["1 555 201 0123", "phone", "+15552010123"],
    ["+1 (555) 201\u20110123", "phone", "+15552010123"],
    ["\u202a+15552010123\u202c", "phone", "+15552010123"],
    ["+44 (0)20 7946 0123", "phone", "+442079460123"],
    ["0041 79 555 01 23", "phone", "+41795550123"],
  ])("%s is a %s", (typed, kind, address) => expect(readContact(typed)).toEqual({ kind, address }));

  it.each([null, 7, "", "sam", "sam@", "sam@example", "a b@example.com", "a@b@example.com", "<x>@example.com", `${"a".repeat(250)}@example.com`,
    "555-0123", "155 201 0123", "555 101 0123", "20 7946 0123 99", "+", "+1 555", "call 5552010123"])("%s is neither", (typed) => expect(readContact(typed)).toBeNull());

  it("texts the US and Canada, not the pricier countries that share +1", () => {
    for (const yes of ["+15552010123", "+14162010123", "+17872010123"]) expect(canText(yes), yes).toBe(true);
    for (const no of ["+442079460123", "+18762010123", "+12422010123", "+19002010123"]) expect(canText(no), no).toBe(false);
  });
});

describe("the code and the link", () => {
  it("come together, for 15 minutes, and only their hashes are kept", async () => {
    const made = await createSignIn("poopalz.com", "secret", "c".repeat(64), { now: new Date("2026-12-22T12:00:00Z") });
    const token = new URL(made.url).hash.slice(1);
    expect(made.url).toBe(`https://poopalz.com/signin#${token}`);
    expect(token).toMatch(/^[A-Za-z0-9_-]{43}$/);
    expect(made.code).toMatch(/^\d{6}$/);
    expect(made.tokenHash).toBe(await sha256Hex(token));
    expect(made.codeHash).toBe(await hashCode("secret", made.code, "c".repeat(64)));
    expect(made.codeHash).not.toBe(await hashCode("secret", made.code, "d".repeat(64)));
    expect(made.expiresAt.toISOString()).toBe("2026-12-22T12:15:00.000Z");
    expect(made.codeHash).not.toBe(await hashCode("another secret", made.code, "c".repeat(64)));
    expect(newSecret()).not.toBe(newSecret());
  });

  it("the email says the same in text and HTML, with the app's name escaped", () => {
    const mail = signInEmail("Salt & Co", { code: "012345", url: "https://a.example/signin#t" });
    expect(mail.subject).toBe("012345 is your Salt & Co code");
    for (const part of [mail.text, mail.html]) for (const words of ["012345", "https://a.example/signin#t", "15 minutes"]) expect(part).toContain(words);
    expect(mail.html).toContain("Salt &amp; Co");
    const link = signInEmail("Salt & Co", { url: "https://a.example/signin#t" });
    expect(link.subject).toBe("Sign in to Salt & Co");
    expect(link.text).not.toContain("code");
  });
});

describe("texting", () => {
  const sender = { keySid: "SK1", keySecret: "s", serviceSid: "VA1", templateSid: "HJ1" };
  const message = { code: "012345", token: "t0k-en" };
  const twilio = (status: number, code?: number) => vi.fn<typeof fetch>(async () => Response.json({ code }, { status }));

  it("asks Twilio Verify to send our own code", async () => {
    const fetcher = twilio(201);
    await textCode(sender, "+15552010123", message, fetcher);
    // First closes any code Twilio still has open, or it could send that one again.
    expect(fetcher.mock.calls[0]).toMatchObject(["https://verify.twilio.com/v2/Services/VA1/Verifications/%2B15552010123", { body: "Status=canceled" }]);
    const [url, init] = fetcher.mock.calls[1];
    expect(url).toBe("https://verify.twilio.com/v2/Services/VA1/Verifications");
    expect(Object.fromEntries(new URLSearchParams(init!.body as string))).toEqual({ To: "+15552010123", Channel: "sms", CustomCode: "012345", TemplateSid: "HJ1" });
    expect((init!.headers as Record<string, string>).authorization).toBe(`Basic ${btoa("SK1:s")}`);
    await reportTextUsed(sender, "+15552010123", fetcher);
    expect(fetcher.mock.calls[2]).toMatchObject(["https://verify.twilio.com/v2/Services/VA1/Verifications/%2B15552010123", { body: "Status=approved" }]);
  });

  it("uses the wording with the link once there is some, and fills in its token", async () => {
    const fetcher = twilio(201);
    await textCode({ ...sender, linkTemplateSid: "HJ2" }, "+15552010123", message, fetcher);
    expect(Object.fromEntries(new URLSearchParams(fetcher.mock.calls[1][1]!.body as string))).toEqual({
      To: "+15552010123", Channel: "sms", CustomCode: "012345", TemplateSid: "HJ2", TemplateCustomSubstitutions: '{"my_custom":"t0k-en"}',
    });
  });

  it.each([[400, 60200, "cannot_text"], [403, 60410, "cannot_text"], [429, 60203, "rate_limited"], [401, 20003, "text_failed"], [500, undefined, "text_failed"]])(
    "Twilio's %s (%s) becomes %s", async (status, code, ours) => {
      vi.spyOn(console, "error").mockImplementation(() => {});
      await expect(textCode(sender, "+15552010123", message, twilio(status, code))).rejects.toMatchObject({ code: ours });
    });

  it("says so when Twilio can't be reached", async () => {
    vi.spyOn(console, "error").mockImplementation(() => {});
    await expect(textCode(sender, "+15552010123", message, async () => { throw new Error("down"); })).rejects.toMatchObject({ status: 502 });
  });
});
