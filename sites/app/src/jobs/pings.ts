import type { PageJob } from "../brain";

/** Whether this browser lets Poopalz ping, and its own question. What it's asked and answers is at the top of `PushAsking.swift`. */
export const pingsJob: PageJob = async (input: { do: "look" | "ask" }) => {
  if (!("Notification" in window)) {
    // Only Safari has `standalone`, and it's false in a tab. A tab on an iPhone or iPad has no pings until it's on the Home Screen.
    const isTab = (navigator as { standalone?: boolean }).standalone === false;
    return { result: isTab ? { value: { pings: "homeScreen" } } : { error: "unsupported" } };
  }
  const said = input.do === "ask" ? await Notification.requestPermission() : Notification.permission;
  return { result: { value: { pings: { default: "neverAsked", granted: "on", denied: "off" }[said] } } };
};
