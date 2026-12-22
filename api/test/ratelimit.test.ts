import { expect, it } from "vitest";
import { clientIp } from "../src/ratelimit";

it.each([
  ["203.0.113.7", "203.0.113.7"],
  ["2001:db8:1:2:3:4:5:6", "2001:db8:1:2::/64"],
  ["2001:0DB8:1:2::9", "2001:db8:1:2::/64"],
  ["2001:db8::1", "2001:db8:0:0::/64"],
])("%s is limited as %s", (ip, key) => expect(clientIp(new Request("https://a.example", { headers: { "cf-connecting-ip": ip } }))).toBe(key));
