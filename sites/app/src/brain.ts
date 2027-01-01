// Runs Packages/PoopalzPages in the browser and does what it asks for. It keeps nothing: ouro-ui#7607's host, which does,
// takes this file's place.
import { ConsoleStdout, File, OpenFile, WASI } from "@bjorn3/browser_wasi_shim";
import type { ComposedNode } from "@/lib/ouro/a2ui-core";
import { exporting, type Export } from "./exporting";
import { framed, unframed, type Packet } from "./packet";
import code from "./PagesWeb.wasm?url";

interface Door {
  memory: WebAssembly.Memory;
  pages_room(count: number): number;
  pages_on(count: number): number;
  pages_reply(): number;
  poo_room(count: number): number;
  poo_on(count: number): number;
  poo_reply(): number;
  play_room(count: number): number;
  play_on(count: number): number;
  play_reply(): number;
}

type Job =
  | { id: string; kind: "random"; input: { count: number } }
  | { id: string; kind: "request"; input: { url: string; method: string; headers: Record<string, string>; body?: number } }
  | { id: string; kind: "App.Export"; input: Export }
  | { id: string; kind: "App.Pings"; input: { do: "look" | "ask" } };

export interface Page {
  tree: ComposedNode;
  /** The part typing should go to next. */
  focus?: string;
  /** Words for a screen reader. */
  say?: string;
}

interface Reply extends Page {
  jobs?: Job[];
  wakeAt?: number;
}

/** The poo in the wheel, as `PooStage` in Packages/PoopalzPages has him. */
export interface Poo {
  state: {
    says: string;
    /** How many things he has said, so the same words again are new. */
    sayings: number;
    /** What a screen reader calls him. */
    spoken: string;
    thumps: number;
    /** Seconds until he needs drawing again, or never while he's asleep. */
    next?: number;
  };
  words: string[];
  numbers: Float32Array;
}

/** Tells him what happened, and gets how he is. */
export type AskPoo = (message: Record<string, unknown>) => Poo;

/** What `App.Throwing` draws, as `Throwing.Scene` in Packages/PoopalzPages has it. */
export interface Scene {
  emoji: string[];
  size: number;
  tag?: { words: string; x: number; y: number; after: number };
  isMoving: boolean;
  value: string;
  buzz?: "light" | "medium";
  news: { name: string; count: number }[];
  /** Nine for each: which emoji, x, y, width and height it's squashed to, turn, scale, opacity, and 1 if it's lifted. */
  sprites: Float32Array;
}

/** Tells the throwing what happened, and gets what to draw. */
export type Play = (message: Record<string, unknown>) => Scene;

export interface Brain {
  askPoo: AskPoo;
  play: Play;
  /** The page as it is now. The same object until something changes. */
  page(): Page;
  tell(message: Record<string, unknown>, bytes?: Uint8Array[]): Page;
  /** Hears each new page. Returns how to stop. */
  onPage(heard: () => void): () => void;
}

export async function openBrain(link: string): Promise<Brain> {
  const lines = () => ConsoleStdout.lineBuffered((line) => console.error(line));
  const wasi = new WASI([], [], [new OpenFile(new File([])), lines(), lines()]);
  const { instance } = await WebAssembly.instantiateStreaming(fetch(code), { wasi_snapshot_preview1: wasi.wasiImport });
  wasi.initialize(instance as Parameters<typeof wasi.initialize>[0]);
  const door = instance.exports as unknown as Door;
  const listeners = new Set<() => void>();
  let reply: Reply;
  let waking: ReturnType<typeof setTimeout> | undefined;

  const tell: Brain["tell"] = (message, given = []) => {
    const bytes = framed({ json: JSON.stringify({ v: 2, now: Date.now(), ...message }), bytes: given });
    const room = door.pages_room(bytes.length);
    new Uint8Array(door.memory.buffer, room, bytes.length).set(bytes);
    const count = door.pages_on(bytes.length);
    if (count < 0) throw new Error("The Swift brain couldn't read a message.");
    const answer = unframed(new Uint8Array(door.memory.buffer, door.pages_reply(), count));
    reply = JSON.parse(answer.json) as Reply;
    // Each answer has a turn of its own. One that came before the screen had drawn what this returns would be drawn over by it.
    for (const job of reply.jobs ?? []) void perform(job, answer).then(({ result, bytes }) => setTimeout(() => tell({ type: "answer", id: job.id, result }, bytes)));
    clearTimeout(waking);
    // What's due within a minute comes on time. `look` finds the rest.
    const due = reply.wakeAt === undefined ? Infinity : reply.wakeAt - Date.now();
    if (due < 60_000) waking = setTimeout(look, Math.max(0, due));
    for (const heard of listeners) heard();
    return reply;
  };

  // A timer set for the time itself stops while the computer sleeps, so the clock is read every second instead.
  const look = () => {
    if (reply.wakeAt !== undefined && Date.now() >= reply.wakeAt) tell({ type: "wake" });
  };
  tell({ type: "start", link });
  setInterval(look, 1000);
  document.addEventListener("visibilitychange", () => {
    look();
    if (document.visibilityState === "visible") tell({ type: "life", state: "foreground" });
  });

  const askPoo: AskPoo = (message) => {
    const bytes = new TextEncoder().encode(JSON.stringify({ now: Date.now() / 1000, ...message }));
    const room = door.poo_room(bytes.length);
    new Uint8Array(door.memory.buffer, room, bytes.length).set(bytes);
    const count = door.poo_on(bytes.length);
    if (count < 0) throw new Error("The poo couldn't read a message.");
    const { json, bytes: [numbers] } = unframed(new Uint8Array(door.memory.buffer, door.poo_reply(), count));
    return { ...(JSON.parse(json) as Omit<Poo, "numbers">), numbers: new Float32Array(numbers!.buffer) };
  };

  const play: Play = (message) => {
    const bytes = new TextEncoder().encode(JSON.stringify(message));
    const room = door.play_room(bytes.length);
    new Uint8Array(door.memory.buffer, room, bytes.length).set(bytes);
    const count = door.play_on(bytes.length);
    if (count < 0) throw new Error("The throwing couldn't read a message.");
    const { json, bytes: [sprites] } = unframed(new Uint8Array(door.memory.buffer, door.play_reply(), count));
    return { ...(JSON.parse(json) as Omit<Scene, "sprites">), sprites: new Float32Array(sprites!.buffer) };
  };

  return {
    askPoo,
    play,
    page: () => reply,
    tell,
    onPage: (heard) => {
      listeners.add(heard);
      return () => void listeners.delete(heard);
    },
  };
}

type Ended = { result: { value: unknown } | { error: "cancelled" | "offline" | "refused" | "timed-out" | "unsupported" }; bytes?: Uint8Array[] };

async function perform(job: Job, { bytes }: Packet): Promise<Ended> {
  if (job.kind === "random") return { result: { value: 0 }, bytes: [crypto.getRandomValues(new Uint8Array(job.input.count))] };
  if (job.kind === "App.Export") return { result: await exporting(job.input) };
  // Before anything here waits, because a browser only asks while it's still the press that wanted it. A tab on an iPhone has none.
  if (job.kind === "App.Pings" && "Notification" in window) {
    const said = job.input.do === "ask" ? await Notification.requestPermission() : Notification.permission;
    return { result: { value: { pings: { default: "neverAsked", granted: "on", denied: "off" }[said] } } };
  }
  // The pages can ask for more than this does yet.
  if (job.kind !== "request") return { result: { error: "unsupported" } };
  const { url, method, headers, body } = job.input;
  try {
    const response = await fetch(url, {
      method, headers, signal: AbortSignal.timeout(30_000),
      ...(body === undefined ? {} : { body: bytes[body] as Uint8Array<ArrayBuffer> }),
    });
    const back = new Uint8Array(await response.arrayBuffer());
    return { result: { value: { status: response.status, headers: Object.fromEntries(response.headers), body: 0 } }, bytes: [back] };
  } catch (error) {
    return { result: { error: error instanceof DOMException && error.name === "TimeoutError" ? "timed-out" : "offline" } };
  }
}
