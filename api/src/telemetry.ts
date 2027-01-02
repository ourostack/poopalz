import { addOne, share, tryNames, type Experiment } from "app-services";
import poopingLines from "../experiments/pooping-lines.json";
import type { Ctx } from "./context";
import { ApiError, json, nowIso, onlyKeys, readJson } from "./http";
import { LIMITS, clientIp, enforce } from "./ratelimit";

export { addOne };

/** Everything the app may count. Neither route takes a token, so nothing here can say who. */
const EVENTS = [
  "signup_done", "invite_sent", "invite_accepted", "drop_logged",
  // From opening the app to sending one.
  // Older apps count opening the send page.
  "opened", "send_sheet",
  // "How'd it go?", opened from the line under the wheel.
  "details_saved", "details_skipped", "kept_picture",
  "badge_earned", "badge_tapped", "saw_review",
  // Whether a phone gets pings, each at most once a day.
  "pings_on", "pings_off", "pings_never_asked", "pings_broken",
  // Without opening the app.
  "reacted_from_push",
  // In a loo, each once a visit.
  "push_tapped", "came_in", "came_too_late", "couldnt_come_in", "barged_in", "had_company", "chucked", "poured", "flung", "reacted", "left_something", "streak_up", "got_one_in", "splatted", "never_connected", "never_got_back",
];
/** "Somebody used the loo again, two weeks after their first time." The phone works that out, and says it once. */
const COMING_BACK = /^(first|again_w[1248])_(app|loo|drawing)$|^used_this_week$/;
/** What somebody did, whether it worked and roughly how long it took. The app names them in `ProductEvent.did`. */
const DID = /^did\.drop-log\.(worked|failed|cancelled)\.(under_300ms|under_1s|under_3s|under_10s|longer)$/;
/** What's being tried, and what each version may count. The app reads the same files. */
const TRIED = new Set([poopingLines as Experiment].flatMap(tryNames));
/**
 * All PostHog gets, as each day's totals: how the app is used. A new count stays with us unless it's added here. Leave out
 * anything about a poo, a loo or a nudge, because the health data page promises to ask before a new company gets those.
 */
const FOR_POSTHOG = /^(signup_done|invite_sent|invite_accepted|opened|used_this_week|pings_\w+|badge_tapped|(first|again_w[1248])_(app|drawing))$/;
const REPORT_KEYS = [
  "kind", "diagnosticId", "environment", "platform", "appVersion", "buildNumber", "osVersion", "deviceModel", "timestampBegin", "timestampEnd",
  "exceptionType", "signal", "exceptionCode", "terminationReason", "hangDurationMilliseconds", "frames",
];

/** What an Android or a web report may say besides its kind, its ID and what its error and its frames are called. */
const PLAIN_SHAPES: Record<string, RegExp> = {
  environment: /^[a-z]{1,20}$/,
  appVersion: /^[\w.+-]{1,80}$/,
  buildNumber: /^[\w.+-]{1,80}$/,
  osVersion: /^[\w .,:()+-]{1,80}$/,
  deviceModel: /^[\w .,:()+-]{1,80}$/,
  timestampBegin: /^\d{4}-\d\d-\d\dT[\d:.]{8,12}Z$/,
  timestampEnd: /^\d{4}-\d\d-\d\dT[\d:.]{8,12}Z$/,
};

/**
 * Whether an Android or a web report says only where the code stopped. An error's own message can quote what somebody typed, and
 * a page's address can hold an invite's code after its `#`, so neither has a place here: an error is its type, and a file is its name.
 */
function saysOnlyWhere(report: Record<string, unknown>): boolean {
  const { kind, diagnosticId, platform, exceptionType, signal, hangDurationMilliseconds, frames = [], ...rest } = report;
  const isCount = (value: unknown) => value === undefined || (Number.isSafeInteger(value) && (value as number) >= 0);
  const fits = (value: unknown, shape: RegExp) => value === undefined || (typeof value === "string" && shape.test(value));
  return fits(exceptionType, /^[\w.$]{1,200}$/) && isCount(signal) && isCount(hangDurationMilliseconds)
    && Object.entries(rest).every(([key, value]) => Object.hasOwn(PLAIN_SHAPES, key) && fits(value, PLAIN_SHAPES[key]!))
    && Array.isArray(frames) && frames.length <= 64 && frames.every((frame) => {
      if (typeof frame !== "object" || frame === null || Array.isArray(frame)) return false;
      const { function: name, file, buildId, line, column, offset, ...more } = frame as Record<string, unknown>;
      return Object.keys(more).length === 0 && [line, column, offset].every(isCount) && fits(file, /^[\w.$+-]{1,200}$/) && fits(buildId, /^[\w-]{1,80}$/)
        && fits(name, /^(?!.*: )[^/#\r\n\u2028\u2029]{1,300}$/);
    });
}

/** Older builds also send `told`, which changes nothing. */
export async function postEvents(c: Ctx): Promise<Response> {
  const body = await readJson(c.request);
  onlyKeys(body, ["name", "build", "told"]);
  if (!EVENTS.includes(body.name as string) && !COMING_BACK.test(String(body.name)) && !DID.test(String(body.name)) && !TRIED.has(body.name as string)) throw new ApiError(400, "invalid_event", "The app doesn't count that.");
  if (typeof body.build !== "string" || !/^[0-9.]{1,20}$/.test(body.build)) throw new ApiError(400, "invalid_build", "build must be a build number.");
  await enforce(c.env.DB, [[LIMITS.telemetryPerIp, clientIp(c.request)]]);
  await addOne(c.env.DB, body.name as string, body.build);
  if (FOR_POSTHOG.test(body.name as string)) await share(c.env.DB, body.name as string);
  return json({ ok: true }, 202);
}

/** Keeps one crash or hang report, until the hourly clean-up finds it 90 days old. Sending it again changes nothing. */
export async function postDiagnostics(c: Ctx): Promise<Response> {
  const body = await readJson(c.request);
  onlyKeys(body, REPORT_KEYS);
  const report = JSON.stringify(body);
  if ((body.kind !== "crash" && body.kind !== "hang") || typeof body.diagnosticId !== "string" || !/^[\w-]{8,80}$/.test(body.diagnosticId) || report.length > 16_384
    || ((body.platform === "android" || body.platform === "web") && !saysOnlyWhere(body))) {
    throw new ApiError(400, "invalid_report", "That isn't a crash or hang report.");
  }
  const db = c.env.DB;
  await enforce(db, [[LIMITS.telemetryPerIp, clientIp(c.request)]]);
  await db.prepare("INSERT OR IGNORE INTO diagnostics (id, received_at, report) VALUES (?1, ?2, ?3)").bind(body.diagnosticId, nowIso(), report).run();
  return json({ ok: true }, 202);
}
