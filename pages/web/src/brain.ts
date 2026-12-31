// The rules and pages in Packages/PoopalzPages, built for the browser. ouro-ui#7607's host takes this file's place.
import { ConsoleStdout, File, OpenFile, WASI } from "@bjorn3/browser_wasi_shim";
import type { ComposedNode } from "@/lib/ouro/a2ui-core";
import { framed, unframed } from "./packet";

interface Door {
  memory: WebAssembly.Memory;
  pages_room(count: number): number;
  pages_on(count: number): number;
  pages_reply(): number;
}

export interface Brain {
  tell(message: Record<string, unknown>): ComposedNode;
  /** Draws each page the brain asked to be woken for. Returns how to stop. */
  onWake(draw: (tree: ComposedNode) => void): () => void;
}

export async function openBrain(): Promise<Brain> {
  const lines = () => ConsoleStdout.lineBuffered((line) => console.error(line));
  const wasi = new WASI([], [], [new OpenFile(new File([])), lines(), lines()]);
  const { instance } = await WebAssembly.instantiateStreaming(fetch("/PagesWeb.wasm"), { wasi_snapshot_preview1: wasi.wasiImport });
  wasi.initialize(instance as Parameters<typeof wasi.initialize>[0]);
  const door = instance.exports as unknown as Door;
  let wakeAt: number | undefined;
  const tell: Brain["tell"] = (message) => {
    const bytes = framed({ json: JSON.stringify({ v: 2, now: Date.now(), ...message }), bytes: [] });
    const room = door.pages_room(bytes.length);
    new Uint8Array(door.memory.buffer, room, bytes.length).set(bytes);
    const count = door.pages_on(bytes.length);
    if (count < 0) throw new Error("The Swift brain couldn't read a message.");
    const reply = new Uint8Array(door.memory.buffer, door.pages_reply(), count);
    const answer = JSON.parse(unframed(reply).json) as { tree: ComposedNode; wakeAt?: number };
    wakeAt = answer.wakeAt;
    return answer.tree;
  };
  const onWake: Brain["onWake"] = (draw) => {
    const look = () => {
      if (wakeAt !== undefined && Date.now() >= wakeAt) draw(tell({ type: "wake" }));
    };
    // A timer set for the time itself stops while the computer sleeps, so the clock is read every second instead.
    const timer = setInterval(look, 1000);
    document.addEventListener("visibilitychange", look);
    return () => {
      clearInterval(timer);
      document.removeEventListener("visibilitychange", look);
    };
  };
  return { tell, onWake };
}
