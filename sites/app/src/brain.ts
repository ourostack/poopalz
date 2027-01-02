// Runs Packages/PoopalzPages in the browser and does what it asks for. It keeps next to nothing (kept.ts):
// ouro-ui#7607's host, which keeps everything, takes this file's place.
import { ConsoleStdout, File, OpenFile, WASI } from "@bjorn3/browser_wasi_shim";
import type { ComposedNode } from "@/lib/ouro/a2ui-core";
import type { Draw } from "./draw";
import { jobs } from "./lists";
import { setting, type SettingJob } from "./kept";
import { framed, unframed, type Packet } from "./packet";
import code from "./PagesWeb.wasm?url";

interface Door {
  memory: WebAssembly.Memory;
  pages_room(count: number): number;
  pages_on(count: number): number;
  pages_reply(): number;
  /** A part that draws at every frame has the same three, by a name of its own. */
  [call: `${string}_room` | `${string}_on`]: (count: number) => number;
  [call: `${string}_reply`]: () => number;
}

type Job =
  | { id: string; kind: "random"; input: { count: number } }
  | { id: string; kind: "request"; input: { url: string; method: string; headers: Record<string, string>; body?: number } }
  | ({ id: string } & SettingJob)
  | { id: string; kind: `App.${string}`; input: unknown };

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

export interface Brain {
  draw: Draw;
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
  if (document.visibilityState === "hidden") tell({ type: "life", state: "background" });
  setInterval(look, 1000);
  document.addEventListener("visibilitychange", () => {
    look();
    tell({ type: "life", state: document.visibilityState === "visible" ? "foreground" : "background" });
  });

  const draw: Draw = (name, message) => {
    const bytes = new TextEncoder().encode(JSON.stringify(message));
    const room = door[`${name}_room`](bytes.length);
    new Uint8Array(door.memory.buffer, room, bytes.length).set(bytes);
    const count = door[`${name}_on`](bytes.length);
    if (count < 0) throw new Error(`The Swift behind ${name} couldn't read a message.`);
    return unframed(new Uint8Array(door.memory.buffer, door[`${name}_reply`](), count));
  };

  return {
    draw,
    page: () => reply,
    tell,
    onPage: (heard) => {
      listeners.add(heard);
      return () => void listeners.delete(heard);
    },
  };
}

export type Ended = { result: { value: unknown } | { error: "missing" | "damaged" | "locked" | "offline" | "refused" | "timed-out" | "cancelled" | "unsupported" }; bytes?: Uint8Array[] };

/**
 * Does a job of a page's own in this browser. It's called before anything waits, because a browser only asks somebody
 * something while it's still the press that wanted it.
 */
export type PageJob = (input: any, packet: Packet) => Promise<Ended>;

async function perform(job: Job, packet: Packet): Promise<Ended> {
  if (job.kind === "random") return { result: { value: 0 }, bytes: [crypto.getRandomValues(new Uint8Array(job.input.count))] };
  if (job.kind === "setting-read" || job.kind === "setting-write" || job.kind === "setting-delete") return setting(job);
  // The pages can ask for more than this does yet.
  if (job.kind !== "request") return (await jobs[job.kind]?.(job.input, packet)) ?? { result: { error: "unsupported" } };
  const { url, method, headers, body } = job.input;
  try {
    const response = await fetch(url, {
      method, headers, signal: AbortSignal.timeout(30_000),
      ...(body === undefined ? {} : { body: packet.bytes[body] as Uint8Array<ArrayBuffer> }),
    });
    const back = new Uint8Array(await response.arrayBuffer());
    return { result: { value: { status: response.status, headers: Object.fromEntries(response.headers), body: 0 } }, bytes: [back] };
  } catch (error) {
    return { result: { error: error instanceof DOMException && error.name === "TimeoutError" ? "timed-out" : "offline" } };
  }
}
