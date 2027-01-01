// Ouro HX's rule for things laid out round a centre and turned until one clicks into place at the top: a picker wheel, a
// ring of reactions. Where each thing sits, how a turning finger is followed, where a flick comes to rest and which
// thing is then on top. Decision: docs/decisions/2026-12-29-ring-and-turn.md. The page: standard/hx/turn.md.
//
// Web vendors this file from a release as `ouro-turn.mts`; Apple, Android and Windows port it and pass
// `turn.cases.json`. The drawing, the touch and the buzz are each kit's own. It imports nothing.
//
// Angles are degrees, clockwise from the top. A rotation is how far the whole ring has turned: it isn't kept within a
// circle, so a ring that went round twice still knows which way it came. Times are seconds, speeds degrees a second.

/** What makes a turn feel as it does. A component may give its own. */
export interface TurnSettings {
  /** The share of its speed a coasting ring still has after one second. */
  friction: number;
  /** The fastest a flick can send it. */
  fastest: number;
  /** At this speed or slower it stops coasting and settles on a stop. */
  slowest: number;
  /** A finger that has rested this long before it lifts isn't a flick. */
  heldFor: number;
  /** A touch that moved less than this, in points, is a tap. */
  tapWithin: number;
  /** The spring that settles it, from rest. Under reduced motion it eases there in `reducedFor` seconds instead. */
  spring: { response: number; damping: number };
  reducedFor: number;
}

export const TURN: TurnSettings = Object.freeze({
  friction: 0.18,
  fastest: 2400,
  slowest: 40,
  heldFor: 0.08,
  tapWithin: 8,
  spring: Object.freeze({ response: 0.38, damping: 0.55 }),
  reducedFor: 0.15,
});

/** A ring under a finger: how far it has turned, how fast it's going, and the finger's last angle and when that was. */
export interface Turning {
  rotation: number;
  speed: number;
  angle: number;
  at: number;
}

/** Halves go away from zero, as Swift's `rounded()` does, so every kit settles a tie the same way. */
const round = (value: number) => Math.sign(value) * Math.floor(Math.abs(value) + 0.5) || 0;
const wrap = (index: number, count: number) => ((index % count) + count) % count || 0;
/** The same angle, as the short way round: from -180 to 180. */
const short = (angle: number) => angle - 360 * round(angle / 360);

/** Where thing `index` of `count` sits: its angle, and its offset from the centre for a ring of radius 1 (y grows down). */
export function place(index: number, count: number): { angle: number; x: number; y: number } {
  const angle = (index * 360) / count;
  const turn = (angle * Math.PI) / 180;
  return { angle, x: Math.sin(turn), y: -Math.cos(turn) };
}

/** The angle of a point, given as its offset from the centre (y grows down). */
export const angleOf = (x: number, y: number): number => (Math.atan2(x, -y) * 180) / Math.PI;

/** The thing at the top of a ring turned this far. */
export const onTop = (rotation: number, count: number): number => wrap(round((-rotation * count) / 360), count);

/** The thing under a finger at `angle`, on a ring turned this far. */
export const under = (angle: number, rotation: number, count: number): number => wrap(round(((angle - rotation) * count) / 360), count);

/** The rotation nearest this one that has a thing exactly at the top. */
export const nearestStop = (rotation: number, count: number): number => (round((rotation * count) / 360) * 360) / count || 0;

/** The rotation that puts thing `index` at the top, the short way round from where the ring is. */
export const stopFor = (index: number, rotation: number, count: number): number =>
  nearestStop(rotation + short((-index * 360) / count - rotation), count);

/** A finger lands on the ring, which stops where it is. */
export const grab = (rotation: number, angle: number, at: number): Turning => ({ rotation, speed: 0, angle, at });

/**
 * The finger moves to `angle`. The ring turns with it, and its speed is averaged over time and not per report, because
 * phones report a finger 60, 120 or 240 times a second: after a sixtieth of a second, 0.6 of the old speed is left.
 */
export function follow(turning: Turning, angle: number, at: number): Turning {
  const moved = short(angle - turning.angle);
  const time = Math.max(at - turning.at, 1 / 240);
  const kept = 0.6 ** (time * 60);
  return { rotation: turning.rotation + moved, speed: turning.speed * kept + (moved / time) * (1 - kept), angle, at };
}

/**
 * The finger lifts. The ring coasts for `coastFor` seconds to `stopsAt` (`coast` gives every moment between), then
 * settles on `rest`. A finger that had rested, or a person who asked for less motion, gets no coast.
 */
export function release(turning: Turning, at: number, count: number, reduced = false, settings: TurnSettings = TURN): { rest: number; stopsAt: number; coastFor: number } {
  const speed = Math.min(Math.abs(turning.speed), settings.fastest);
  const flicked = !reduced && at - turning.at <= settings.heldFor && speed > settings.slowest;
  const coastFor = flicked ? Math.log(settings.slowest / speed) / Math.log(settings.friction) : 0;
  const stopsAt = coast(turning, coastFor, settings);
  return { rest: nearestStop(stopsAt, count), stopsAt, coastFor };
}

/** How far a ring let go like this has turned after `time` seconds of coasting. */
export function coast({ rotation, speed }: Pick<Turning, "rotation" | "speed">, time: number, settings: TurnSettings = TURN): number {
  const start = Math.max(-settings.fastest, Math.min(settings.fastest, speed));
  return rotation + (start * (settings.friction ** time - 1)) / Math.log(settings.friction);
}

/** One case in standard/hx/turn.cases.json: what is done, with what, and what must come of it. */
export interface TurnCase {
  why: string;
  do: "place" | "angleOf" | "onTop" | "under" | "stopFor" | "drag";
  with: Record<string, number | boolean | number[][]>;
  expect: Record<string, number>;
}
export interface TurnCases {
  version: string;
  /** How far a number may be from the case's and still pass. */
  tolerance: number;
  cases: TurnCase[];
}

/** What this rule gives for a case. */
export function runTurnCase({ do: what, with: given }: Pick<TurnCase, "do" | "with">): Record<string, number> {
  const n = (name: string) => given[name] as number;
  switch (what) {
    case "place":
      return place(n("index"), n("count"));
    case "angleOf":
      return { angle: angleOf(n("x"), n("y")) };
    case "onTop":
      return { index: onTop(n("rotation"), n("count")) };
    case "under":
      return { index: under(n("angle"), n("rotation"), n("count")) };
    case "stopFor":
      return { rotation: stopFor(n("index"), n("rotation"), n("count")) };
    case "drag": {
      // `finger` is each report of it: [seconds, angle]. The first lands, the rest move, and it lifts at `lifts`.
      const [[at, angle], ...moves] = given["finger"] as [[number, number], ...[number, number][]];
      let turning = grab(n("rotation"), angle, at);
      for (const [when, where] of moves) turning = follow(turning, where, when);
      const { rest, stopsAt, coastFor } = release(turning, n("lifts"), n("count"), given["reduced"] === true);
      return { rotation: turning.rotation, speed: turning.speed, coastFor, stopsAt, rest, index: onTop(rest, n("count")) };
    }
  }
}

/** What differs between what this rule gives and what the case says. Empty when they agree. */
export function turnCaseDifferences(c: TurnCase, tolerance = 0.001): string[] {
  const got = runTurnCase(c);
  return [...new Set([...Object.keys(c.expect), ...Object.keys(got)])]
    .filter((name) => !(Math.abs((got[name] ?? NaN) - (c.expect[name] ?? NaN)) <= tolerance))
    .map((name) => `${name}: ${got[name]} where the case says ${c.expect[name]}`);
}
