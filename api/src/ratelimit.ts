import { ApiError } from "./http";

export interface Limit {
  bucket: string;
  max: number;
  windowSeconds: number;
}

/** Per-hour limits. Generous for real people, tight enough to stop scripts. */
export const LIMITS = {
  accountsPerIp: { bucket: "acct-ip", max: 20, windowSeconds: 3600 },
  signInsPerIp: { bucket: "signin-ip", max: 100, windowSeconds: 3600 },
  challengesPerIp: { bucket: "challenge-ip", max: 600, windowSeconds: 3600 },
  appKeysPerIp: { bucket: "app-key-ip", max: 60, windowSeconds: 3600 },
  codesPerIp: { bucket: "email-ip", max: 20, windowSeconds: 3600 },
  codesPerAddress: { bucket: "email-to", max: 5, windowSeconds: 3600 },
  /** Six digits can be guessed, given enough codes. Past either of these an email carries only its link. */
  codesPerAddressDay: { bucket: "code-to-day", max: 10, windowSeconds: 86_400 },
  emailedCodesPerDay: { bucket: "code-day", max: 500, windowSeconds: 86_400 },
  textsPerIpDay: { bucket: "text-ip-day", max: 20, windowSeconds: 86_400 },
  /** Everyone's texts together, so a script with many addresses still can't run up the bill. */
  textsPerDay: { bucket: "text-day", max: 300, windowSeconds: 86_400 },
  telemetryPerIp: { bucket: "telemetry-ip", max: 300, windowSeconds: 3600 },
  handleChecksPerIp: { bucket: "handle-ip", max: 600, windowSeconds: 3600 },
  accountChecksPerIp: { bucket: "exists-ip", max: 600, windowSeconds: 3600 },
  handleChangesPerAccount: { bucket: "handle-acct", max: 10, windowSeconds: 3600 },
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

/** Who's asking. One home or phone gets a whole IPv6 /64, so it counts as one address. */
export function clientIp(request: Request): string {
  const ip = request.headers.get("cf-connecting-ip") ?? "unknown";
  if (!ip.includes(":")) return ip;
  const [head, tail] = ip.toLowerCase().split("::").map((half) => half.split(":").filter(Boolean));
  const groups = tail ? [...head, ...Array(Math.max(0, 8 - head.length - tail.length)).fill("0"), ...tail] : head;
  return `${groups.slice(0, 4).map((group) => group.replace(/^0+(?=.)/, "")).join(":")}::/64`;
}

/**
 * Fixed-window counter in D1. Checks every (limit, subject) pair in one batch
 * and throws 429 if any is over. Counts are incremented even when the request
 * is refused, so hammering does not reset the window. A third value counts for more than one.
 */
export async function enforce(db: D1Database, checks: Array<[Limit, string, number?]>): Promise<void> {
  const now = Math.floor(Date.now() / 1000);
  const stmts = checks.map(([limit, subject, count = 1]) => {
    const window = Math.floor(now / limit.windowSeconds);
    const expires = (window + 1) * limit.windowSeconds;
    return db
      .prepare(
        `INSERT INTO rate_limits (key, count, expires_at) VALUES (?1, ?3, ?2)
         ON CONFLICT(key) DO UPDATE SET count = count + ?3
         RETURNING count, expires_at`,
      )
      .bind(`${limit.bucket}:${subject}:${window}`, expires, count);
  });
  const results = await db.batch<{ count: number; expires_at: number }>(stmts);
  results.forEach((res, i) => {
    const row = res.results[0];
    const limit = checks[i][0];
    if (row && row.count > limit.max) {
      const retryAfter = Math.max(1, row.expires_at - now);
      throw new ApiError(429, "rate_limited", "Whoa there, slow down! Try again later.", {
        "retry-after": String(retryAfter),
      });
    }
  });
}

/** Like `enforce`, but answers instead of refusing: false when any limit is over. */
export async function allows(db: D1Database, checks: Array<[Limit, string]>): Promise<boolean> {
  try {
    await enforce(db, checks);
    return true;
  } catch (err) {
    if (err instanceof ApiError && err.status === 429) return false;
    throw err;
  }
}
