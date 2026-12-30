import { LIMITS as SHARED, type Limit } from "app-services";

export { allows, clientIp, enforce } from "app-services";

/** Generous for real people, tight enough to stop scripts. Signing up and in has app-services' own. */
export const LIMITS = {
  ...SHARED,
  telemetryPerIp: { bucket: "telemetry-ip", max: 300, windowSeconds: 3600 },
  handleChecksPerIp: { bucket: "handle-ip", max: 600, windowSeconds: 3600 },
  accountChecksPerIp: { bucket: "exists-ip", max: 600, windowSeconds: 3600 },
  handleChangesPerAccount: { bucket: "handle-acct", max: 10, windowSeconds: 3600 },
  /** Whoever finds out where somebody's idea news goes can buzz their phone, so not for long. The board asks again later. */
  ideasNewsPerAccount: { bucket: "ideas-news", max: 20, windowSeconds: 3600 },
  dropsPerAccount: { bucket: "drop-acct", max: 60, windowSeconds: 3600 },
  dropsPerIp: { bucket: "drop-ip", max: 300, windowSeconds: 3600 },
  reactionsPerAccount: { bucket: "react-acct", max: 300, windowSeconds: 3600 },
  reactionsPerIp: { bucket: "react-ip", max: 1000, windowSeconds: 3600 },
  picturesPerAccount: { bucket: "pic-acct", max: 60, windowSeconds: 3600 },
  picturesPerIp: { bucket: "pic-ip", max: 300, windowSeconds: 3600 },
  /** Going in to a loo, reconnecting included. */
  playsPerAccount: { bucket: "play-acct", max: 600, windowSeconds: 3600 },
  playsPerIp: { bucket: "play-ip", max: 2000, windowSeconds: 3600 },
  logWritesPerAccount: { bucket: "log-acct", max: 300, windowSeconds: 3600 },
  logWritesPerIp: { bucket: "log-ip", max: 1000, windowSeconds: 3600 },
  bowlKeysPerAccount: { bucket: "bowl-acct", max: 20, windowSeconds: 3600 },
  palsPerAccount: { bucket: "pal-acct", max: 60, windowSeconds: 3600 },
  /** You hear when somebody you invited signs up, so this bounds how many numbers one account can watch. */
  invitesSentPerAccount: { bucket: "invite-sent", max: 50, windowSeconds: 86_400 },
  findsPerAccount: { bucket: "find-acct", max: 20, windowSeconds: 3600 },
  /**
   * Numbers and emails looked up, however many went at once. Whoever tries every number that starts with the same six
   * digits, 10,000 of them, needs 20 days on one account, where the hourly limit alone allowed it in 10 hours. Picking 150 people
   * with three each still fits in a day.
   */
  lookedUpPerAccountDay: { bucket: "looked-acct-day", max: 500, windowSeconds: 86_400 },
  /** So that more accounts don't make it quick. Homes and offices share an address. */
  lookedUpPerIpDay: { bucket: "looked-ip-day", max: 2000, windowSeconds: 86_400 },
  palsPerIp: { bucket: "pal-ip", max: 200, windowSeconds: 3600 },
} satisfies Record<string, Limit>;
