import { DurableObject } from "cloudflare:workers";
import type { Env } from "./env";
import { addOne } from "./telemetry";
import { isPooType, normalizeEmoji, readable, type PooType } from "./types";

/**
 * One loo: everybody going at the same time, and any pals who came in to keep them company (loo.ts finds the way here).
 * It decides who's in, and passes on what they throw. What's on the screen lives on the phones there, and one of them
 * hands it to whoever comes in, so nothing about the play is stored. The sockets can sleep: between messages this object
 * costs nothing.
 *
 * Somebody pooping is in until they flush. When their phone goes away they fall asleep instead, and their place stays for
 * `ASLEEP_FOR_MS`. It closes when nobody pooping is left, unless it's one for pals who came `late`, after whoever they
 * came to see had flushed. That one stays while any of them do, or whoever it was has come `back` without a new poo.
 *
 * Builds from before loos (`v` 1) hear the messages they know, and end when the first person here leaves.
 */
export class Room extends DurableObject<Env> {
  /** Messages each socket sent in the current second. Forgotten when the room sleeps, which only happens when it's quiet. */
  private busy = new WeakMap<WebSocket, { second: number; count: number }>();
  /** When each phone last hit a face, and when the 🚽 last flushed itself, so nobody can keep either going. */
  private hit = new WeakMap<WebSocket, number>();
  private filled = 0;
  private loo: Loo = empty();
  /** Pairs who parted while this was awake, so one still on their way in isn't let in to the other. */
  private parted: Array<[string, string]> = [];
  /** A loo that has closed never opens again, so nobody walks in while it's being cleared away. */
  private closed = false;
  /** The last thing being written for a late pal. */
  private turn: Promise<void> = Promise.resolve();

  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair("ping", "pong"));
    ctx.blockConcurrencyWhile(async () => { this.loo = { ...empty(), ...(await ctx.storage.get<Loo>("loo")) }; });
  }

  /**
   * Gives somebody a place, or refuses. Their phone comes next (`fetch`). Two people never meet if one has blocked the
   * other, or if they aren't pals and only one has a build that says strangers can share a loo.
   */
  async sit(guest: Guest, name: string): Promise<Seated | null> {
    this.loo.name = name;
    const back = this.person(guest.id);
    if (back && back.drop === guest.drop) {
      Object.assign(back, { v: guest.v, strangers: guest.strangers, anyKind: guest.anyKind });
      // Late for another poo by now, so that's the one what they chuck is about, unless whoever had it is in here with them.
      const { late } = guest;
      if (late && back.late && (late.host === back.late.host || !this.loo.people.some((one) => one.id === late.host))) back.late = late;
      return this.seated(back);
    }
    for (;;) {
      const others = [...this.loo.people];
      const ties = await this.ties(guest, others);
      if (this.loo.people.some((one) => !others.includes(one))) continue; // Somebody came in meanwhile.
      if (this.closed || this.person(guest.id)) return null;
      const people = this.loo.people;
      if (people.length >= FULL) {
        await this.total("loo_full");
        return null;
      }
      for (const one of people) {
        if (ties.blocked.has(one.id) || this.parted.some((pair) => pair.includes(one.id) && pair.includes(guest.id))) return null;
        if (!ties.pals.has(one.id) && !(guest.strangers && one.strangers) && !(guest.v === 1 && one.v === 1)) return null;
      }
      const { late } = guest;
      // Neither may walk in on a poo they weren't told about.
      if ((late || guest.back) && people.some((one) => one.drop && !ties.toldMe.has(one.drop))) return null;
      if (late) {
        if (this.parted.some((pair) => pair.includes(late.host) && pair.includes(guest.id))) return null;
        // Whoever they came to see may be in somebody else's loo by now. Only their own is this pal's to walk in to.
        if (people.length > 0 && !people.some((one) => one.late?.drop === late.drop || (one.id === late.host && one.back))) return null;
      }
      if (guest.visiting) {
        const pal = people.find((one) => one.drop === guest.visiting && one.arrived);
        // An old build takes the first person here for the one it came to see.
        if (!pal || (guest.v === 1 && pal.seat !== 0)) return null;
      }
      const seat = this.loo.next++;
      const me: Person = {
        id: guest.id, name: guest.name, drop: guest.drop, kind: guest.kind, picture: guest.picture, v: guest.v, strangers: guest.strangers, anyKind: guest.anyKind,
        seat, hue: this.freeHue(), arrived: false, came: Date.now(), left: Date.now(), pals: [], told: [], late, back: guest.back,
      };
      for (const one of people) {
        if (!ties.pals.has(one.id)) continue;
        me.pals.push(one.seat);
        one.pals.push(seat);
        if (ties.iTold.has(one.id)) me.told.push(one.seat);
        if (one.drop && ties.toldMe.has(one.drop)) one.told.push(seat);
      }
      people.push(me);
      await this.save();
      return this.seated(me);
    }
  }

  /** Whether whoever has this poo is in here, their phone too, but so is somebody this one can't meet because of a block. */
  async hides(drop: string, id: string): Promise<boolean> {
    if (!this.loo.people.some((one) => one.drop === drop && one.arrived)) return false;
    const { blocked } = await this.ties({ id, drop: null }, this.loo.people);
    return this.loo.people.some((one) => blocked.has(one.id) || this.parted.some((pair) => pair.includes(one.id) && pair.includes(id)));
  }

  /** Lets in the phone of somebody who has a place. */
  async fetch(request: Request): Promise<Response> {
    const me = this.person(request.headers.get(GUEST) ?? "");
    if (!me) return new Response(null, { status: 409 });
    // The same account again is its phone reconnecting, or another phone of theirs: one at a time.
    const before = this.socket(me.seat);
    const chucked = before && this.hangUp(before, { t: me.v === 2 ? "moved" : "over" });
    const [client, server] = Object.values(new WebSocketPair());
    this.ctx.acceptWebSocket(server);
    server.serializeAttachment({ seat: me.seat, since: Date.now(), chucked: 0 } satisfies Line);
    const first = !me.arrived;
    Object.assign(me, { arrived: true, left: null, ...(first && { came: Date.now() }) });

    if (me.v === 1) {
      say(server, { t: "hi", you: me.seat, kind: readable(this.loo.people.find((one) => one.seat === 0)?.kind ?? "goodOl", me.anyKind), people: this.others(me).map((one) => ({ seat: one.seat, name: this.name(one, me) })) });
    } else {
      say(server, { t: "hi", you: me.seat, loo: this.loo.name, f: this.loo.f, people: this.look(me), drop: me.drop ?? undefined, score: this.loo.score, mine: this.loo.scores[me.id] ?? 0, late: me.late?.name, back: me.back });
    }
    for (const one of this.others(me)) {
      if (one.v !== 1) continue;
      this.tell(one, { t: "came", seat: me.seat, name: this.name(me, one) });
      if (first && isPooping(me) && this.sees(one, me)) this.tell(one, { t: "too", seat: me.seat, name: me.name, kind: me.kind && readable(me.kind, one.anyKind) });
    }
    this.tellAll();
    const host = this.others(me).find((one) => one.v === 2 && this.socket(one.seat));
    if (host) this.tell(host, { t: "hand", to: me.seat });

    // How full loos get is about people going.
    if (this.loo.people.some((one) => one.drop !== null)) this.loo.most = Math.max(this.loo.most, this.lines().length);
    await this.save();
    await this.count(me, chucked);
    await this.came(me);
    await this.met();
    return new Response(null, { status: 101, webSocket: client });
  }

  /** Somebody visiting is pooping too, or what somebody had brewing has landed. Null when they aren't here. */
  async too(id: string, drop: string, kind: PooType, told: string[]): Promise<Seated | null> {
    const me = this.person(id);
    const landed = me?.drop === drop;
    if (!me || (!landed && !this.socket(me.seat))) return null;
    // Nothing more waits for somebody who wasn't told about this one: it would say who that is.
    if (me.late && !told.includes(me.late.host)) me.late = undefined;
    Object.assign(me, { drop, kind, told: this.loo.people.filter((one) => told.includes(one.id)).map((one) => one.seat) });
    await this.save();
    // To an older build that says the two of them are pooping. It only knows the first person's as theirs to answer.
    for (const one of this.others(me)) if (one.v === 1 && !(landed && me.seat === 0) && this.sees(one, me)) this.tell(one, { t: "too", seat: me.seat, name: me.name, kind: readable(kind, one.anyKind) });
    if (me.v === 1) this.tell(me, { t: "too", seat: me.seat, name: me.name, kind: readable(kind, me.anyKind) });
    this.tellAll();
    if (!landed) await this.total("me_too");
    return this.seated(me);
  }

  /**
   * Somebody reacted to a poo that's still going. It falls in on the pooper's phone, which shows everybody, unless it's
   * `thrown` from in here and flying already. True when the pooper is looking, so needs no push.
   */
  async reacted(drop: string, name: string, emoji: string, picture: string | null, at: string, thrown: boolean): Promise<boolean> {
    const them = this.loo.people.find((one) => one.drop === drop);
    if (!them || !this.socket(them.seat) || them.v === 1) return false;
    if (!thrown) this.tell(them, { t: "react", name, emoji, ...(picture && { picture }), at });
    return true;
  }

  /** What somebody's poo looks like: they drew it. */
  async drew(id: string, picture: string): Promise<void> {
    const me = this.person(id);
    if (!me) return;
    me.picture = picture;
    await this.save();
    this.tellAll();
  }

  /**
   * Somebody has come in to keep people company. Which of them are pooping with their phone away, may know who came, and
   * haven't heard it before, with everybody who has come in since: this one first, then the newest.
   */
  async company(id: string): Promise<Company[]> {
    const me = this.person(id);
    if (!me || me.drop !== null) return [];
    // A visitor whose line only blinked was there before their phone went.
    const asleep = this.others(me).filter((one) => isPooping(one) && !this.socket(one.seat) && this.sees(one, me) && me.came > (one.left ?? 0) && !one.heard?.includes(id));
    if (asleep.length === 0) return [];
    for (const one of asleep) one.heard = [...(one.heard ?? []), id];
    await this.save();
    return asleep.map((one) => ({
      id: one.id, drop: one.drop!,
      who: [me, ...this.others(one).filter((pal) => pal !== me && pal.drop === null && pal.came > (one.left ?? 0) && this.socket(pal.seat) && this.sees(one, pal)).sort((a, b) => b.seat - a.seat)]
        .map(({ id, name }) => ({ id, name })),
    }));
  }

  /** They aren't pals any more. The second one goes; somebody pooping gets a loo of their own when their phone comes back. */
  async part(a: string, b: string): Promise<void> {
    this.parted.push([a, b]);
    const [stays, goes] = [this.person(a), this.person(b)];
    if (stays && goes) await this.remove(goes, { over: goes.drop === null || goes.v === 1 });
    await this.notLate((one) => (one.id === a && one.late!.host === b) || (one.id === b && one.late!.host === a));
  }

  /** The poo they came late for has been deleted. */
  async deleted(drop: string): Promise<void> {
    await this.notLate((one) => one.late!.drop === drop);
  }

  /** What these came for isn't theirs to see any more. Whoever has a poo of their own on the go only loses that. */
  private async notLate(which: (one: Person) => boolean): Promise<void> {
    for (const one of this.loo.people.filter((one) => one.late && which(one))) {
      if (one.drop === null) await this.remove(one, { over: true });
      else one.late = undefined;
    }
    if (this.loo.people.length > 0) await this.save();
  }

  /** Whoever they came late to see, if they're looking. */
  private hostOf(one: Person): Person | undefined {
    return one.late && this.others(one).find((other) => other.id === one.late!.host && this.isLooking(other));
  }

  /** Their phone has been heard from lately. One that has lost its signal still has a line for a while. */
  private isLooking(one: Person): boolean {
    const [socket, line] = this.lines().find(([, line]) => line.seat === one.seat) ?? [];
    return socket !== undefined && Date.now() - this.heard(socket, line!) < LOOKING_FOR_MS;
  }

  /** When a phone last said it was there. The app pings every 10 seconds. */
  private heard(socket: WebSocket, { since }: Line): number {
    return Math.max(since, this.ctx.getWebSocketAutoResponseTimestamp(socket)?.getTime() ?? 0);
  }

  /** The phone of somebody late has got here, so now they came. */
  private async came(me: Person): Promise<void> {
    const { late } = me;
    if (!late) return;
    const how = this.hostOf(me) ? "late_met" : "late_alone";
    await this.inTurn(async () => {
      const { meta } = await this.env.DB.prepare("UPDATE late SET came_at = ?3, left_at = ?3 WHERE drop_id = ?1 AND account_id = ?2 AND came_at = ''").bind(late.drop, me.id, new Date().toISOString()).run();
      if (meta.changes) await this.total(how);
    });
  }

  /** Whoever came late and is on the screen with the pal they came to see has been seen. What they chucked before that waits until it's been shown. */
  private async met(): Promise<void> {
    const seen = this.loo.people.filter((one) => this.socket(one.seat) && this.hostOf(one));
    if (seen.length === 0) return;
    // After what's still being kept, or that would wait for somebody who has just watched it land.
    await this.inTurn(() => this.env.DB.batch(seen.map((one) => this.env.DB.prepare("UPDATE late SET seen = 1 WHERE drop_id = ?1 AND account_id = ?2 AND things = '[]'").bind(one.late!.drop, one.id))));
  }

  /** Keeps a few of the things a late pal chucks, for when whoever they came to see is back. */
  private keep(me: Person, { id, kind, emoji, picture }: Thing): Promise<void> {
    const thing: Waiting = { id, kind, ...(emoji && { emoji }), ...(picture && { picture }) };
    return this.inTurn(async () => {
      if (!me.late || this.hostOf(me)) return;
      const db = this.env.DB;
      const { drop } = me.late;
      const row = await db.prepare("SELECT things, seen FROM late WHERE drop_id = ?1 AND account_id = ?2").bind(drop, me.id).first<{ things: string; seen: number }>();
      if (!row) return;
      const things = withThing(row.seen ? [] : JSON.parse(row.things), thing);
      if (!things) return;
      await db
        .prepare("UPDATE late SET things = ?3, left_at = ?4, came_at = CASE seen WHEN 1 THEN ?4 ELSE came_at END, seen = 0 WHERE drop_id = ?1 AND account_id = ?2")
        .bind(drop, me.id, JSON.stringify(things), new Date().toISOString())
        .run();
    });
  }

  /** One at a time, as each reads what the last one wrote. One that fails only costs that. */
  private inTurn(what: () => Promise<unknown>): Promise<void> {
    this.turn = this.turn.then(what).then(() => {}, (error) => console.error("late pal's things failed", error));
    return this.turn;
  }

  /** Who has this seat, for somebody else here. */
  async at(id: string, seat: number): Promise<{ id: string; named: boolean } | null> {
    const me = this.person(id);
    const them = me && this.others(me).find((one) => one.seat === seat);
    return them ? { id: them.id, named: this.sees(me, them) } : null;
  }

  /** They've gone somewhere else or deleted their account, or they're `done`: they flushed, maybe on another phone of theirs. */
  async out(id: string, done = false): Promise<void> {
    const me = this.person(id);
    if (me) await this.remove(me, { moved: !done, done, flush: isPooping(me) });
  }

  async webSocketMessage(socket: WebSocket, data: string | ArrayBuffer): Promise<void> {
    const line = socket.deserializeAttachment() as Line | null;
    const me = line && this.loo.people.find((one) => one.seat === line.seat);
    if (!me || typeof data !== "string" || data.length > 16_384 || this.tooBusy(socket)) return;
    let message: Record<string, unknown>;
    try {
      message = JSON.parse(data) ?? {};
    } catch {
      return;
    }
    if (message.t === "bye") {
      await this.remove(me, { flush: isPooping(me) });
    } else if (message.t === "in") {
      await this.scored(me, message.mine);
    } else if (message.t === "splat") {
      if (Date.now() - (this.hit.get(socket) ?? 0) < HITS_EVERY_MS || !this.others(me).some((one) => one.seat === message.to)) return;
      this.hit.set(socket, Date.now());
      this.tellNew({ t: "splat", by: me.seat, to: message.to });
    } else if (message.t === "put") {
      // A build from before loos doesn't say which flush a thing is from.
      const thing = cleanThing(message.thing, this.loo.f, me.v === 1 ? this.loo.f : undefined, me.seat);
      if (!thing) return;
      if (message.chucked === true) socket.serializeAttachment({ ...line, chucked: line.chucked + 1 } satisfies Line);
      for (const [other, { seat }] of this.lines()) if (other !== socket) say(other, { t: "put", thing: this.asReadBy(seat, thing) });
      if (message.chucked === true && me.late) await this.keep(me, thing);
    } else if (message.t === "all" && Array.isArray(message.things)) {
      const things = message.things.slice(0, 100).map((thing) => cleanThing(thing, this.loo.f, me.v === 1 ? 0 : undefined)).filter((thing) => thing !== null);
      if (things.length === 0) return;
      for (const [other, { seat }] of this.lines()) if (other !== socket && (message.to === undefined || message.to === seat)) say(other, { t: "all", things: things.map((thing) => this.asReadBy(seat, thing)) });
    }
  }

  async webSocketClose(socket: WebSocket): Promise<void> {
    await this.gone(socket);
  }

  async webSocketError(socket: WebSocket): Promise<void> {
    await this.gone(socket);
  }

  /** Who has stopped answering, and whose place has been kept long enough? A phone that loses its signal never says goodbye. */
  async alarm(): Promise<void> {
    for (const [socket, line] of this.lines()) if (Date.now() - this.heard(socket, line) >= SILENT_FOR_MS) await this.gone(socket);
    for (const one of [...this.loo.people]) if (one.left !== null && Date.now() >= keptUntil(one)) {
      await this.remove(one);
      if (one.arrived && isPooping(one)) await this.total("nodded_off");
    }
    if (this.loo.people.length > 0) await this.save();
  }

  // Who's here

  private person(id: string): Person | undefined {
    return this.loo.people.find((one) => one.id === id);
  }

  /** Everybody else whose phone has got here. */
  private others(me: Person): Person[] {
    return this.loo.people.filter((one) => one !== me && one.arrived);
  }

  /** `them` is a pal of `viewer`, who may know they're here: nobody learns about a poo they were left out of. */
  private sees(viewer: Person, them: Person): boolean {
    return viewer === them || (viewer.pals.includes(them.seat) && (them.drop === null || them.told.includes(viewer.seat)));
  }

  private name(them: Person, viewer: Person): string | undefined {
    return this.sees(viewer, them) ? them.name : undefined;
  }

  /** Everybody, as one of them may see it. A name and a kind only go to pals. A stranger is a pal's pal, if that pal is here. */
  private look(viewer: Person): Face[] {
    return this.loo.people.filter((one) => one.arrived).map((one) => {
      const face: Face = { seat: one.seat, hue: one.hue, poo: isPooping(one), asleep: this.socket(one.seat) === undefined };
      if (this.sees(viewer, one)) return { ...face, ...(one.id === viewer.late?.host && { host: true }), name: one.name, kind: one.kind ? readable(one.kind, viewer.anyKind) : undefined, picture: one.picture };
      // A pal who left you out looks like anybody else you don't know.
      const pal = this.others(viewer).find((between) => between !== one && this.sees(viewer, between) && between.pals.includes(one.seat));
      return { ...face, pal: pal?.name };
    });
  }

  private asReadBy(seat: number, thing: Thing): Thing {
    return { ...thing, kind: readable(thing.kind, this.loo.people.find((one) => one.seat === seat)?.anyKind ?? false) };
  }

  private seated(me: Person): Seated {
    return {
      late: me.late?.drop ?? null,
      met: me.back ? this.loo.people.some((one) => one.late?.host === me.id && one.arrived && this.isLooking(one)) : this.hostOf(me) !== undefined,
      see: this.others(me).filter((one) => this.sees(one, me) && this.socket(one.seat)).map((one) => one.id),
      asleep: this.others(me).filter((one) => isPooping(one) && this.sees(one, me) && !this.socket(one.seat)).map((one) => one.id),
      first: this.loo.people.find((one) => one.seat === 0)?.drop ?? null,
    };
  }

  private freeHue(): number {
    const used = this.loo.people.map((one) => one.hue);
    const often = (hue: number) => used.filter((one) => one === hue).length;
    return Array.from({ length: HUES }, (_, hue) => hue).sort((a, b) => often(a) - often(b) || a - b)[0];
  }

  /** How `guest` stands to everybody here. */
  private async ties(guest: Pick<Guest, "id" | "drop">, others: Person[]) {
    const db = this.env.DB;
    const ids = JSON.stringify(others.map((one) => one.id));
    const drops = JSON.stringify(others.flatMap((one) => one.drop ?? []));
    const [pals, blocked, toldMe, iTold] = await db.batch<{ id: string }>([
      db.prepare("SELECT pal_id AS id FROM pals WHERE account_id = ?1 AND pal_id IN (SELECT value FROM json_each(?2))").bind(guest.id, ids),
      db.prepare(
        `SELECT blocked_id AS id FROM blocks WHERE account_id = ?1 AND blocked_id IN (SELECT value FROM json_each(?2))
         UNION SELECT account_id FROM blocks WHERE blocked_id = ?1 AND account_id IN (SELECT value FROM json_each(?2))`,
      ).bind(guest.id, ids),
      db.prepare("SELECT drop_id AS id FROM drop_recipients WHERE to_id = ?1 AND drop_id IN (SELECT value FROM json_each(?2))").bind(guest.id, drops),
      db.prepare("SELECT to_id AS id FROM drop_recipients WHERE drop_id = ?1 AND to_id IN (SELECT value FROM json_each(?2))").bind(guest.drop ?? "", ids),
    ]);
    const set = ({ results }: D1Result<{ id: string }>) => new Set(results.map((row) => row.id));
    return { pals: set(pals), blocked: set(blocked), toldMe: set(toldMe), iTold: set(iTold) };
  }

  // The phones

  private lines(): Array<[WebSocket, Line]> {
    return this.ctx
      .getWebSockets()
      .map((socket) => [socket, socket.deserializeAttachment()] as [WebSocket, Line | null])
      .filter((one): one is [WebSocket, Line] => one[1] !== null && one[0].readyState === WebSocket.OPEN);
  }

  private socket(seat: number): WebSocket | undefined {
    return this.lines().find(([, line]) => line.seat === seat)?.[0];
  }

  /** Shuts a phone's line, and answers how many it chucked. All at once, so a new line for the same seat is never taken for it. */
  private hangUp(socket: WebSocket, last?: unknown): number {
    const line = socket.deserializeAttachment() as Line | null;
    socket.serializeAttachment(null);
    if (last) say(socket, last);
    shut(socket);
    return line?.chucked ?? 0;
  }

  private tell(one: Person, message: unknown): void {
    const socket = this.socket(one.seat);
    if (socket) say(socket, message);
  }

  private tellNew(message: unknown): void {
    for (const one of this.loo.people) if (one.v === 2) this.tell(one, message);
  }

  /** Somebody says how many they've got in the 🚽 so far. Every `FILLS_IT` in all, it flushes itself. */
  private async scored(me: Person, mine: unknown): Promise<void> {
    const had = this.loo.scores[me.id] ?? 0;
    if (typeof mine !== "number" || !Number.isInteger(mine) || mine <= had || mine > 1e6) return;
    const before = this.loo.score;
    this.loo.score += Math.min(mine - had, 100);
    this.loo.scores[me.id] = mine;
    this.tellNew({ t: "in", score: this.loo.score });
    const full = Math.floor(this.loo.score / FILLS_IT);
    if (full > Math.floor(before / FILLS_IT) && Date.now() - this.filled > FILLS_AGAIN_MS) {
      this.filled = Date.now();
      this.tellNew({ t: "flush", by: me.seat, f: ++this.loo.f, full: full * FILLS_IT });
    }
    await this.save();
  }

  /** Who's here now, to every phone. The whole list each time, so nobody can miss a change. */
  private tellAll(): void {
    for (const one of this.loo.people) if (one.v === 2) this.tell(one, { t: "who", people: this.look(one), drop: one.drop ?? undefined });
  }

  private tooBusy(socket: WebSocket): boolean {
    const second = Math.floor(Date.now() / 1000);
    const last = this.busy.get(socket);
    const count = last?.second === second ? last.count + 1 : 1;
    this.busy.set(socket, { second, count });
    return count > 80;
  }

  /** A phone went away by itself. Whoever it was keeps their place for now. */
  private async gone(socket: WebSocket): Promise<void> {
    const line = socket.deserializeAttachment() as Line | null;
    const me = line && this.loo.people.find((one) => one.seat === line.seat);
    if (!me) return;
    const chucked = this.hangUp(socket);
    me.left = Date.now();
    this.tellAll();
    await this.save();
    await this.count(me, chucked);
  }

  /** Somebody goes for good. A flush takes everything down the pan on every phone. */
  private async remove(me: Person, { over = false, moved = false, done = false, flush = false } = {}): Promise<void> {
    if (!this.loo.people.includes(me)) return;
    const socket = this.socket(me.seat);
    const { name } = this.loo;
    this.loo.people = this.loo.people.filter((one) => one !== me);
    if (flush) this.loo.f++;
    const chucked = socket && this.hangUp(socket, me.v === 2 && (moved || done) ? { t: moved ? "moved" : "done" } : over || moved || done ? { t: "over" } : undefined);
    for (const one of [...this.loo.people]) {
      if (one.v === 2) {
        if (flush) this.tell(one, { t: "flush", by: me.seat, f: this.loo.f });
      } else {
        this.tell(one, { t: "left", seat: me.seat });
      }
    }
    if (this.loo.people.some(keepsOpen)) {
      await this.save();
      this.tellAll();
      // Whoever came to see somebody who went in here, when only late pals are left.
      if (!this.loo.people.some((one) => one.drop !== null)) for (const one of this.loo.people.filter((one) => !keepsOpen(one))) await this.remove(one, { over: true });
      if (me.seat === 0) for (const one of this.loo.people.filter((one) => one.v === 1)) await this.remove(one, { over: true });
    } else {
      await this.close();
    }
    await this.count(me, chucked);
    // Unless they've come straight back.
    if (!this.person(me.id)) await this.env.DB.prepare("DELETE FROM here WHERE account_id = ?1 AND loo = ?2").bind(me.id, name).run();
    await this.stayed(me);
    if (flush && !moved && me.arrived) await this.total("flushed");
  }

  /** Nobody is left who keeps it open. */
  private async close(): Promise<void> {
    const { people, name, most, score } = this.loo;
    this.loo = empty();
    this.closed = true;
    const counts = this.lines().map(([socket, { seat }]) => [people.find((one) => one.seat === seat), this.hangUp(socket, { t: "over" })] as const);
    await this.ctx.storage.deleteAll();
    await this.env.DB.prepare("DELETE FROM here WHERE loo = ?1").bind(name).run();
    for (const [one, chucked] of counts) if (one) await this.count(one, chucked);
    for (const one of people) await this.stayed(one);
    if (score >= FILLS_IT) await this.total("loo_filled");
    if (most > 0) await this.total(`loo_of_${most < 4 ? most : most < 8 ? "4_to_7" : "8_up"}`);
  }

  private async save(): Promise<void> {
    await this.ctx.storage.put("loo", this.loo);
    const soonest = Math.min(...this.loo.people.map((one) => (one.left === null ? Date.now() + CHECK_EVERY_MS : keptUntil(one))));
    await this.ctx.storage.setAlarm(Math.max(Date.now() + 1000, soonest));
  }

  // Counts

  /** Adds what a phone chucked to today's totals, never who chucked it. */
  private async count(me: Person, chucked = 0): Promise<void> {
    if (chucked > 0) await this.total(me.drop === null ? "chucked_by_pal" : "chucked_by_sender", chucked);
  }

  /** How long somebody was here, as one of four lengths. */
  private async stayed({ arrived, came, left, drop, late, back }: Person): Promise<void> {
    if (!arrived) return;
    const minutes = ((left ?? Date.now()) - came) / 60_000;
    await this.total(`${drop !== null ? "sat" : late ? "visited_late" : back ? "came_back" : "visited"}_${minutes < 1 ? "under_1" : minutes < 5 ? "1_to_5" : minutes < 15 ? "5_to_15" : "over_15"}_min`);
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

/** How many fit. The next one gets a loo of their own. */
const FULL = 30;
/** Somebody pooping put their phone in a pocket, or opened something else. */
const ASLEEP_FOR_MS = 600_000;
/** Long enough for a visitor to come back from a lift or a switch from Wi-Fi. */
const BACK_WITHIN_MS = 20_000;
/** Long enough for a phone to get to the place it was given, so nobody who never came keeps a loo open. */
const ON_THE_WAY_MS = 30_000;
const CHECK_EVERY_MS = 20_000;
const SILENT_FOR_MS = 35_000;
/** Longer than one ping of the app's, and shorter than two. */
const LOOKING_FOR_MS = 15_000;
/** How many it takes for the 🚽 to flush itself. */
const FILLS_IT = 25;
const FILLS_AGAIN_MS = 5000;
const HITS_EVERY_MS = 300;
/** Ouro's avatar colours. */
const HUES = 8;

/** Somebody with one brewing 🚨 keeps the loo open too, but hasn't started, and has nothing to flush. On an older build it's a poo like any other. */
const isPooping = (one: Person) => one.drop !== null && (one.kind !== "warning" || one.v === 1);

const keepsOpen = (one: Person) => one.drop !== null || one.late !== undefined || one.back === true;

const keptUntil = (one: Person) => (one.left ?? 0) + (!one.arrived ? ON_THE_WAY_MS : one.drop === null ? BACK_WITHIN_MS : ASLEEP_FOR_MS);

/** The header that says whose phone it is, from the API to the room. */
export const GUEST = "x-poopalz-guest";

/** Somebody who wants a place. The API has already checked who they are and what they may see. */
export interface Guest {
  id: string;
  name: string;
  /** The drop they're there with, and its kind. Null when they're visiting. */
  drop: string | null;
  kind: PooType | null;
  /** What they drew it as (pictures.ts). */
  picture?: string;
  /** The drop they tapped, when they're visiting. */
  visiting?: string;
  /** That one was flushed before they got here (loo.ts). */
  late?: Late;
  /** They flushed, and are back to see who came. */
  back?: true;
  /** 2 for builds that know about loos. */
  v: 1 | 2;
  /** Their build has told them that strangers can turn up. */
  strangers: boolean;
  /** Their build can read a kind it doesn't know (types.ts). */
  anyKind: boolean;
}

/** The poo somebody came late for, and whose it is. */
export interface Late { drop: string; host: string; name: string }

/** A thing that waits for whoever it was chucked at: only what it looked like. */
export interface Waiting { id: string; kind: string; emoji?: string; picture?: string }

export interface Seated {
  /** The drop they came late for. */
  late: string | null;
  /** The pal they came late to see is looking. For somebody who's back, a pal who came late to see them is. */
  met: boolean;
  /** Who is looking at the screen and sees them there by name, so needs no push. */
  see: string[];
  /** Who is pooping in here with their phone away, and may know they're here. */
  asleep: string[];
  /** The drop of the first person here, which is all an old build can join. */
  first: string | null;
}

/** Somebody whose phone is away, and the pals who have come to keep them company. */
export interface Company { id: string; drop: string; who: { id: string; name: string }[] }

interface Loo {
  /** Its name in `here`. */
  name: string;
  people: Person[];
  /** The next seat. Never given out again, so nobody is taken for somebody who left. */
  next: number;
  /** How many flushes there have been. Anything thrown before the last one is gone. */
  f: number;
  /** The most phones here at once. */
  most: number;
  /** How many everybody here has got in the 🚽, whoever has left too. */
  score: number;
  /** How many of them each account says are theirs. Kept when they go, so coming back never adds them again. */
  scores: Record<string, number>;
}

interface Person {
  id: string;
  name: string;
  drop: string | null;
  kind: PooType | null;
  /** What they drew it as (pictures.ts). */
  picture?: string;
  v: 1 | 2;
  strangers: boolean;
  anyKind: boolean;
  /** All that people who aren't their pals get. */
  seat: number;
  hue: number;
  /** Their phone has been here. Nobody hears about them before that. */
  arrived: boolean;
  /** When it first was. */
  came: number;
  /** When their phone went, or null while it's here. */
  left: number | null;
  /** The seats of their pals, and of the ones who were told about their drop. */
  pals: number[];
  told: number[];
  late?: Late;
  back?: true;
  /** Who has come in while their phone was away, so nobody coming and going tells them twice. */
  heard?: string[];
}

/** What a phone's socket carries while the room sleeps. */
interface Line {
  seat: number;
  since: number;
  chucked: number;
}

/** Somebody here, as one other person sees them. */
interface Face {
  seat: number;
  hue: number;
  poo: boolean;
  asleep: boolean;
  /** Whoever a late pal came to see: they're back. */
  host?: true;
  name?: string;
  kind?: PooType;
  /** What they drew their poo as. Phones that can't get it draw the kind. */
  picture?: string;
  /** The pal they came through, for somebody you don't know. */
  pal?: string;
}

/** One thing on the screen, as whoever touched it last left it. Places are 0 to 1 across the screen, whatever its size. */
interface Thing {
  id: string;
  kind: string;
  /** What to draw instead of the kind. Builds that don't know it draw the kind. */
  emoji?: string;
  /** The picture to draw instead (pictures.ts). Phones that may not see it draw the emoji or the kind. */
  picture?: string;
  /** Counts up each time somebody touches it, so every phone agrees which touch was last. */
  n: number;
  by: number;
  x: number;
  y: number;
  vx: number;
  vy: number;
  held: boolean;
  /** Let go of by a finger that had it, so it counts if it goes in the 🚽. */
  thrown?: true;
  /** Seconds since that touch, for somebody who has just come in. */
  age: number;
  /** How many flushes there had been when it was thrown. */
  f: number;
}

const PICTURE = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;

/** How many wait, for each poo a pal came late for. */
const WAIT_AT_MOST = 10;

/**
 * With one more, or null if there's nothing to add. Once it's full, one of a kind takes the place of one there are several
 * of, so somebody who pours 💩 for a minute and then sends a 🌹 has left a 🌹.
 */
export function withThing(things: Waiting[], thing: Waiting): Waiting[] | null {
  if (things.length < WAIT_AT_MOST) return [...things, thing];
  const look = ({ kind, emoji, picture }: Waiting) => picture ?? emoji ?? kind;
  if (things.some((one) => look(one) === look(thing))) return null;
  const often = things.map((one) => things.filter((other) => look(other) === look(one)).length);
  const most = Math.max(...often);
  return most === 1 ? null : [...things.filter((_, i) => i !== often.lastIndexOf(most)), thing];
}

const empty = (): Loo => ({ name: "", people: [], next: 0, f: 0, most: 0, score: 0, scores: {} });

/** Only these fields, each checked, so nothing typed can ever pass through. Null for anything that has been flushed. */
function cleanThing(value: unknown, flushes: number, from?: number, by?: number): Thing | null {
  const v = (value ?? {}) as Record<string, unknown>;
  const between = (x: unknown, low: number, high: number) => typeof x === "number" && x >= low && x <= high;
  const whole = (x: unknown, high: number) => between(x, 0, high) && Number.isInteger(x);
  const seat = by ?? v.by;
  if ((from ?? v.f) !== flushes) return null;
  if (typeof v.id !== "string" || !/^[0-9a-f]{8}$/.test(v.id) || !isPooType(v.kind) || typeof v.held !== "boolean") return null;
  if (!whole(v.n, 1e9) || !whole(seat, 1e6) || !between(v.x, 0, 1) || !between(v.y, 0, 1)) return null;
  if (!between(v.vx, -20, 20) || !between(v.vy, -20, 20) || !between(v.age, 0, 1e6)) return null;
  const emoji = normalizeEmoji(v.emoji);
  return { id: v.id, kind: v.kind, ...(emoji && { emoji }), ...(typeof v.picture === "string" && PICTURE.test(v.picture) && { picture: v.picture }), n: v.n, by: seat, x: v.x, y: v.y, vx: v.vx, vy: v.vy, held: v.held, ...(v.thrown === true && { thrown: true }), age: v.age, f: flushes } as Thing;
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
