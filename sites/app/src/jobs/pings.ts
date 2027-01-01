import type { PageJob } from "../brain";

/** Whether this browser lets Poopalz ping, and its own question. What it's asked and answers is at the top of `PushAsking.swift`. */
export const pingsJob: PageJob = async (input: { do: "look" | "ask" }) => {
  // A tab on an iPhone has none.
  if (!("Notification" in window)) return { result: { error: "unsupported" } };
  const said = input.do === "ask" ? await Notification.requestPermission() : Notification.permission;
  return { result: { value: { pings: { default: "neverAsked", granted: "on", denied: "off" }[said] } } };
};
