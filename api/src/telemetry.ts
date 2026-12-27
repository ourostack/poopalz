import type { Ctx } from "./context";
import { ApiError, json, nowIso, onlyKeys, readJson } from "./http";
import { LIMITS, clientIp, enforce } from "./ratelimit";

/** Everything the app may count. Neither route takes a token, so nothing here can say who. */
const EVENTS = [
  "signup_done", "invite_sent", "invite_accepted", "drop_logged",
  // From opening the app to sending one.
  // Older apps count opening the send page.
  "opened", "send_sheet",
  // "How'd it go?", opened from the line under the wheel.
  "details_saved", "details_skipped", "kept_picture",
  "badge_earned", "badge_tapped", "saw_review",
  // Without opening the app.
  "reacted_from_push",
  // In a loo, each once a visit.
  "push_tapped", "came_in", "came_too_late", "couldnt_come_in", "barged_in", "had_company", "chucked", "poured", "flung", "reacted", "left_something", "streak_up", "got_one_in", "splatted", "never_connected", "never_got_back",
];
/** "Somebody used the loo again, two weeks after their first time." The phone works that out, and says it once. */
const COMING_BACK = /^(first|again_w[1248])_(app|loo|drawing)$|^used_this_week$/;
const REPORT_KEYS = [
  "kind", "diagnosticId", "environment", "platform", "appVersion", "buildNumber", "osVersion", "deviceModel", "timestampBegin", "timestampEnd",
  "exceptionType", "signal", "exceptionCode", "terminationReason", "hangDurationMilliseconds", "frames",
];
const KEEP_DAYS = 90;

/** Adds one, or `many`, to today's count of `name`. The API's own counts go under the build "api". */
export const addOne = (db: D1Database, name: string, build = "api", many = 1): Promise<unknown> =>
  db
    .prepare("INSERT INTO event_counts (day, build, name, count) VALUES (?1, ?2, ?3, ?4) ON CONFLICT(day, build, name) DO UPDATE SET count = count + ?4")
    .bind(nowIso().slice(0, 10), build, name, many)
    .run();

export async function postEvents(c: Ctx): Promise<Response> {
  const body = await readJson(c.request);
  onlyKeys(body, ["name", "build"]);
  if (!EVENTS.includes(body.name as string) && !COMING_BACK.test(String(body.name))) throw new ApiError(400, "invalid_event", "The app doesn't count that.");
  if (typeof body.build !== "string" || !/^[0-9.]{1,20}$/.test(body.build)) throw new ApiError(400, "invalid_build", "build must be a build number.");
  await enforce(c.env.DB, [[LIMITS.telemetryPerIp, clientIp(c.request)]]);
  await addOne(c.env.DB, body.name as string, body.build);
  return json({ ok: true }, 202);
}

/** Keeps one crash or hang report. Sending it again changes nothing. */
export async function postDiagnostics(c: Ctx): Promise<Response> {
  const body = await readJson(c.request);
  onlyKeys(body, REPORT_KEYS);
  const report = JSON.stringify(body);
  if ((body.kind !== "crash" && body.kind !== "hang") || typeof body.diagnosticId !== "string" || !/^[\w-]{8,80}$/.test(body.diagnosticId) || report.length > 16_384) {
    throw new ApiError(400, "invalid_report", "That isn't a crash or hang report.");
  }
  const db = c.env.DB;
  await enforce(db, [[LIMITS.telemetryPerIp, clientIp(c.request)]]);
  await db.batch([
    db.prepare("DELETE FROM diagnostics WHERE received_at < ?1").bind(new Date(Date.now() - KEEP_DAYS * 86_400_000).toISOString()),
    db.prepare("INSERT OR IGNORE INTO diagnostics (id, received_at, report) VALUES (?1, ?2, ?3)").bind(body.diagnosticId, nowIso(), report),
  ]);
  return json({ ok: true }, 202);
}
