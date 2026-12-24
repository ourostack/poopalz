import { DurableObject } from "cloudflare:workers";
import type { Env } from "./env";
import { addOne } from "./telemetry";
import { isPooType } from "./types";

/**
 * The live screen of one drop: the sender, and any pals they told who tapped in. It only passes messages on. What's on
 * the screen lives on the phones there, and the sender's hands it to whoever comes in, so nothing about the play is
 * stored. The sockets can sleep: between messages this object costs nothing.
 *
 * The sender leaving ends it. If their connection drops instead, everybody waits `BACK_WITHIN_MS` for them.
 */
export class Room extends DurableObject<Env> {
  /** Messages each socket sent in the current second. Forgotten when the room sleeps, which only happens when it's quiet. */
  private busy = new WeakMap<WebSocket, { second: number; count: number }>();

  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair("ping", "pong"));
  }

  /** Lets in one phone. The API has already checked who it is and that they may (index.ts, `play`). */
  async fetch(request: Request): Promise<Response> {
    const guest = JSON.parse(decodeURIComponent(request.headers.get(GUEST) ?? "")) as Guest;
    if (!guest.host && !this.host()) return new Response(null, { status: 409 });

    // The same account again is its phone reconnecting: it keeps its seat, and the old socket goes.
    const before = this.people().find(([, who]) => who.id === guest.id);
    const seat = guest.host ? 0 : before?.[1].seat ?? Math.max(0, ...this.people().map(([, who]) => who.seat)) + 1;
    if (before) {
      await this.count(before[0]);
      before[0].serializeAttachment(null);
      // Another phone of theirs, if it is still listening: one phone at a time.
      say(before[0], { t: "over" });
      shut(before[0]);
    }

    const others = this.people();
    const [client, server] = Object.values(new WebSocketPair());
    this.ctx.acceptWebSocket(server);
    const me: Person = { id: guest.id, name: guest.name, seat, since: Date.now(), chucked: 0 };
    server.serializeAttachment(me);

    // Two people here needn't know each other: a name only goes to that person's pals.
    const knows = (id: string) => guest.pals.includes(id);
    say(server, { t: "hi", you: seat, kind: guest.kind, people: others.map(([, who]) => ({ seat: who.seat, name: knows(who.id) ? who.name : undefined })) });
    for (const [socket, who] of others) say(socket, { t: "came", seat, name: knows(who.id) ? me.name : undefined });

    if (!guest.host) {
      if (!(await this.ctx.storage.get("visited"))) {
        await this.ctx.storage.put("visited", true);
        await this.total("drop_had_a_pal_in");
      }
      await this.ctx.storage.setAlarm(Date.now() + BACK_WITHIN_MS);
    }
    return new Response(null, { status: 101, webSocket: client });
  }

  /** Somebody here is pooping too. Shown to the people here who were told, and answers who is here and so needs no push. */
  async too(id: string, kind: string, told: string[]): Promise<string[]> {
    const people = this.people();
    const me = people.find(([, who]) => who.id === id)?.[1];
    if (!me || !this.host()) return [];
    const watching = people.filter(([, who]) => told.includes(who.id));
    for (const [socket] of watching) say(socket, { t: "too", seat: me.seat, name: me.name, kind });
    await this.total("me_too");
    return watching.map(([, who]) => who.id);
  }

  /** They aren't pals with the sender any more. */
  async remove(id: string): Promise<void> {
    for (const [socket, who] of this.people()) if (who.id === id && who.seat !== 0) await this.leave(socket, true);
  }

  async webSocketMessage(socket: WebSocket, data: string | ArrayBuffer): Promise<void> {
    const me = socket.deserializeAttachment() as Person | null;
    if (!me || typeof data !== "string" || data.length > 16_384 || this.tooBusy(socket)) return;
    let message: Record<string, unknown>;
    try {
      message = JSON.parse(data) ?? {};
    } catch {
      return;
    }
    if (message.t === "bye") {
      if (me.seat === 0) await this.end();
      else await this.leave(socket);
    } else if (message.t === "put") {
      const thing = cleanThing(message.thing, me.seat);
      if (!thing) return;
      if (message.chucked === true) socket.serializeAttachment({ ...me, chucked: me.chucked + 1 });
      for (const [other] of this.people()) if (other !== socket) say(other, { t: "put", thing });
    } else if (message.t === "all" && Array.isArray(message.things)) {
      const to = this.people().find(([other, who]) => other !== socket && who.seat === message.to);
      if (to) say(to[0], { t: "all", things: message.things.slice(0, 100).map((thing) => cleanThing(thing)).filter((thing) => thing !== null) });
    }
  }

  async webSocketClose(socket: WebSocket): Promise<void> {
    await this.gone(socket);
  }

  async webSocketError(socket: WebSocket): Promise<void> {
    await this.gone(socket);
  }

  /** Is the sender still there? Asked while pals are in, because a phone that loses its signal never says goodbye. */
  async alarm(): Promise<void> {
    if (!this.host()) await this.end();
    else if (this.people().length > 1) await this.ctx.storage.setAlarm(Date.now() + BACK_WITHIN_MS);
  }

  private people(): Array<[WebSocket, Person]> {
    return this.ctx
      .getWebSockets()
      .map((socket) => [socket, socket.deserializeAttachment()] as [WebSocket, Person | null])
      .filter((one): one is [WebSocket, Person] => one[1] !== null && one[0].readyState === WebSocket.OPEN)
      .sort(([, a], [, b]) => a.seat - b.seat);
  }

  /** The sender's socket, unless it has stopped answering. The app pings every 10 seconds. */
  private host(): WebSocket | undefined {
    return this.people().find(([socket, who]) => {
      const heard = Math.max(who.since, this.ctx.getWebSocketAutoResponseTimestamp(socket)?.getTime() ?? 0);
      return who.seat === 0 && Date.now() - heard < SILENT_FOR_MS;
    })?.[0];
  }

  private tooBusy(socket: WebSocket): boolean {
    const second = Math.floor(Date.now() / 1000);
    const last = this.busy.get(socket);
    const count = last?.second === second ? last.count + 1 : 1;
    this.busy.set(socket, { second, count });
    return count > 80;
  }

  /** A socket went away by itself. */
  private async gone(socket: WebSocket): Promise<void> {
    const me = socket.deserializeAttachment() as Person | null;
    if (!me) return;
    if (me.seat !== 0) return this.leave(socket);
    await this.count(socket);
    socket.serializeAttachment(null);
    await this.ctx.storage.setAlarm(Date.now() + BACK_WITHIN_MS);
  }

  private async leave(socket: WebSocket, over = false): Promise<void> {
    const me = socket.deserializeAttachment() as Person;
    await this.count(socket);
    socket.serializeAttachment(null);
    if (over) say(socket, { t: "over" });
    shut(socket);
    for (const [other] of this.people()) say(other, { t: "left", seat: me.seat });
  }

  private async end(): Promise<void> {
    for (const [socket] of this.people()) {
      await this.count(socket);
      socket.serializeAttachment(null);
      say(socket, { t: "over" });
      shut(socket);
    }
    await this.ctx.storage.deleteAlarm();
    await this.ctx.storage.deleteAll();
  }

  /** Adds what this socket chucked to today's totals, never who chucked it. */
  private async count(socket: WebSocket): Promise<void> {
    const me = socket.deserializeAttachment() as Person | null;
    if (!me?.chucked) return;
    socket.serializeAttachment({ ...me, chucked: 0 });
    await this.total(me.seat === 0 ? "chucked_by_sender" : "chucked_by_pal", me.chucked);
  }

  /** A lost count is only a lost count: it must never keep somebody in, or a room open. */
  private async total(name: string, many = 1): Promise<void> {
    try {
      await addOne(this.env.DB, name, "api", many);
    } catch (error) {
      console.error("count failed", name, error);
    }
  }
}

/** Long enough to come back from a lift or a switch from Wi-Fi, and how often a room with pals in checks for the sender. */
const BACK_WITHIN_MS = 20_000;
const SILENT_FOR_MS = 35_000;

/** The header that carries a `Guest` from the API to the room. */
export const GUEST = "x-poopalz-guest";

export interface Guest {
  id: string;
  name: string;
  host: boolean;
  /** The kind of poo the drop was. */
  kind: string;
  pals: string[];
}

interface Person {
  id: string;
  name: string;
  /** 0 is the sender. The only thing about somebody that people who aren't their pals get. */
  seat: number;
  since: number;
  chucked: number;
}

/** One thing on the screen, as whoever touched it last left it. Places are 0 to 1 across the screen, whatever its size. */
interface Thing {
  id: string;
  kind: string;
  /** Counts up each time somebody touches it, so every phone agrees which touch was last. */
  n: number;
  by: number;
  x: number;
  y: number;
  vx: number;
  vy: number;
  held: boolean;
  /** Seconds since that touch, for somebody who has just come in. */
  age: number;
}

/** Only these fields, each checked, so nothing typed can ever pass through. */
function cleanThing(value: unknown, by?: number): Thing | null {
  const v = (value ?? {}) as Record<string, unknown>;
  const between = (x: unknown, low: number, high: number) => typeof x === "number" && x >= low && x <= high;
  const whole = (x: unknown, high: number) => between(x, 0, high) && Number.isInteger(x);
  const seat = by ?? v.by;
  if (typeof v.id !== "string" || !/^[0-9a-f]{8}$/.test(v.id) || !isPooType(v.kind) || typeof v.held !== "boolean") return null;
  if (!whole(v.n, 1e9) || !whole(seat, 1e6) || !between(v.x, 0, 1) || !between(v.y, 0, 1)) return null;
  if (!between(v.vx, -20, 20) || !between(v.vy, -20, 20) || !between(v.age, 0, 1e6)) return null;
  return { id: v.id, kind: v.kind, n: v.n, by: seat, x: v.x, y: v.y, vx: v.vx, vy: v.vy, held: v.held, age: v.age } as Thing;
}

function say(socket: WebSocket, message: unknown): void {
  try {
    socket.send(JSON.stringify(message));
  } catch {
    // It has just gone. Its close arrives next.
  }
}

function shut(socket: WebSocket): void {
  try {
    socket.close(1000);
  } catch {
    // Already shut.
  }
}
