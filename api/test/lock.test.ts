import { describe, expect, it } from "vitest";
import { lock, readKeys } from "../src/lock";
import { bytes, receiver, text, unlock } from "./unlock";

describe("the lock on a push", () => {
  it("opens as the standard says, and only for whoever it's for", async () => {
    // RFC 8291, section 5.
    const p256dh = "BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4";
    const point = bytes(p256dh);
    const privateKey = await crypto.subtle.importKey("jwk", { kty: "EC", crv: "P-256", d: "q1dXpw3UpT5VOmu_cf_v6ih07Aems3njxI-JWgLcM94", x: text(point.slice(1, 33)), y: text(point.slice(33)) }, { name: "ECDH", namedCurve: "P-256" }, false, ["deriveBits"]);
    const example = { keys: { p256dh, auth: "BTBZMqHH6r4Tts7J_aSIgg" }, privateKey };
    const theirs = "DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN";
    expect(await unlock(example, bytes(theirs))).toBe("When I grow up, I want to be a watermelon");

    const [one, two] = [await lock(example.keys, "Ari 💩"), await lock(example.keys, "Ari 💩")];
    expect([await unlock(example, one), await unlock(example, two)]).toEqual(["Ari 💩", "Ari 💩"]);
    // The same words never look the same twice.
    expect(text(one.slice(86))).not.toBe(text(two.slice(86)));
    await expect(unlock({ ...example, privateKey: (await receiver()).privateKey }, one)).rejects.toThrow();
  });

  it("takes only keys it can lock with", async () => {
    const { keys } = await receiver();
    expect(await readKeys({ ...keys, more: 1 })).toEqual(keys);
    // The last is the right size, and not on the curve.
    for (const bad of [undefined, null, "keys", {}, { p256dh: keys.p256dh }, { ...keys, auth: "short" }, { ...keys, p256dh: "A" + keys.p256dh.slice(1) }, { ...keys, p256dh: "B" + "A".repeat(86) }]) expect(await readKeys(bad)).toBeUndefined();
  });
});
