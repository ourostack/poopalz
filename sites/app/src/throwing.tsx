import { useContext, useEffect, useRef, useState, type PointerEvent } from "react";
import type { OuroScreenPartProps } from "@/components/ouro/ouro-screen/ouro-screen";
import { DrawContext } from "./draw";

/** What `App.Throwing` draws, as `Throwing.Scene` in Packages/PoopalzPages has it. */
interface Scene {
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

/** How far one is drawn past the edge, so none is cut off flat. */
const spill = 60;
const cream = "#fcf5eb", brown = "#71421d";

/** Draws what Packages/PoopalzPages/Sources/PoopalzPages/Throwing.swift says is there. */
function painter(canvas: HTMLCanvasElement) {
  const context = canvas.getContext("2d")!;
  const family = getComputedStyle(canvas).fontFamily;
  // Each emoji is written once and then drawn as a picture, which a full loo needs to keep up.
  const pictures = new Map<string, HTMLCanvasElement>();
  let written = "";

  function picture(emoji: string, size: number, sharp: number) {
    let one = pictures.get(emoji);
    if (!one) {
      one = document.createElement("canvas");
      one.width = one.height = Math.ceil(size * 1.5 * sharp);
      const pen = one.getContext("2d")!;
      pen.scale(sharp, sharp);
      pen.font = `${size}px ${family}`;
      pen.textAlign = "center";
      const { actualBoundingBoxAscent: up, actualBoundingBoxDescent: down } = pen.measureText(emoji);
      pen.fillText(emoji, size * 0.75, size * 0.75 + (up - down) / 2);
      pictures.set(emoji, one);
    }
    return one;
  }

  return (scene: Scene, width: number, height: number) => {
    const sharp = window.devicePixelRatio || 1, wide = Math.round((width + 2 * spill) * sharp), tall = Math.round((height + 2 * spill) * sharp);
    if (canvas.width !== wide || canvas.height !== tall) [canvas.width, canvas.height] = [wide, tall];
    if (written !== `${scene.size} ${sharp}`) pictures.clear();
    written = `${scene.size} ${sharp}`;
    context.setTransform(1, 0, 0, 1, 0, 0);
    context.clearRect(0, 0, wide, tall);
    const origin = () => context.setTransform(sharp, 0, 0, sharp, spill * sharp, spill * sharp);
    const count = scene.sprites.length / 9;
    for (let at = 0; at <= count; at++) {
      if (scene.tag?.after === at) {
        const { words, x, y } = scene.tag;
        origin();
        context.font = `800 22px ${family}`;
        context.textAlign = "center";
        context.textBaseline = "middle";
        const long = Math.max(28, context.measureText(words).width + 16);
        context.fillStyle = cream;
        context.beginPath();
        context.roundRect(x, y - 14, long, 28, 14);
        context.fill();
        context.fillStyle = brown;
        context.fillText(words, x + long / 2, y + 1);
      }
      if (at === count) break;
      const [emoji, x, y, across, down, turn, scale, opacity, lifted] = scene.sprites.subarray(at * 9, at * 9 + 9) as unknown as [number, number, number, number, number, number, number, number, number];
      origin();
      context.translate(x, y);
      context.scale(across, down);
      context.rotate(turn);
      context.scale(scale, scale);
      context.globalAlpha = opacity;
      if (lifted) [context.shadowColor, context.shadowBlur, context.shadowOffsetY] = ["rgb(0 0 0 / 0.3)", 8 * sharp, 6 * sharp];
      const side = scene.size * 1.5;
      context.drawImage(picture(scene.emoji[emoji]!, scene.size, sharp), -side / 2, -side / 2, side, side);
      context.globalAlpha = 1;
      context.shadowColor = "transparent";
    }
  };
}

/** `App.Throwing` in pages/parts/App.Throwing.json. Swift decides everything, and this passes on the finger and draws. */
export function Throwing({ node, emit }: OuroScreenPartProps) {
  const { label, lob, room, kind, seat, seats, start, landed = false, over = false } = node.props as Record<"label" | "lob" | "room" | "kind" | "seat" | "start", string> & { seats: string[]; landed?: boolean; over?: boolean };
  const draw = useContext(DrawContext)!;
  const canvas = useRef<HTMLCanvasElement>(null);
  const paint = useRef<ReturnType<typeof painter>>(undefined);
  const size = useRef({ width: 0, height: 0 });
  const frame = useRef(0);
  const finger = useRef<number | null>(null);
  /** A click that follows a finger is the one it has already had. */
  const touched = useRef(false);
  const [value, setValue] = useState("");

  function tell(type: string, now = performance.now(), more: Record<string, unknown> = {}) {
    if (!size.current.width) return;
    const { json, bytes: [sprites] } = draw("play", { type, now: now / 1000, ...more });
    const scene: Scene = { ...(JSON.parse(json) as Omit<Scene, "sprites">), sprites: new Float32Array(sprites!.buffer) };
    paint.current ??= painter(canvas.current!);
    paint.current(scene, size.current.width, size.current.height);
    setValue(scene.value);
    if (scene.buzz && navigator.userActivation?.hasBeenActive) navigator.vibrate?.(scene.buzz === "light" ? 8 : 16);
    if (scene.isMoving && !frame.current) {
      frame.current = requestAnimationFrame((next) => {
        frame.current = 0;
        latest.current("frame", next);
      });
    }
    for (const { name, count } of scene.news) emit(name, { count });
  }
  const latest = useRef(tell);
  latest.current = tell;

  const show = () => latest.current("show", undefined, {
    ...size.current, still: matchMedia("(prefers-reduced-motion: reduce)").matches, room: { id: room, kind, seat, seats, start, landed, over },
  });
  const shown = useRef(show);
  shown.current = show;
  useEffect(() => shown.current(), [room, kind, seat, seats.join(), start, landed, over]);
  useEffect(() => {
    const watch = new ResizeObserver(([box]) => {
      const { width, height } = box!.contentRect;
      size.current = { width, height };
      shown.current();
    });
    watch.observe(canvas.current!.parentElement!);
    return () => {
      watch.disconnect();
      latest.current("lost");
      cancelAnimationFrame(frame.current);
      frame.current = 0;
    };
  }, []);

  function point(type: string, event: PointerEvent) {
    const box = event.currentTarget.getBoundingClientRect();
    tell(type, event.timeStamp, { x: event.clientX - box.x, y: event.clientY - box.y });
  }

  function down(event: PointerEvent) {
    if (finger.current !== null || event.button !== 0) return;
    event.currentTarget.setPointerCapture(event.pointerId);
    finger.current = event.pointerId;
    touched.current = true;
    point("down", event);
  }

  function lift(event: PointerEvent, type: string) {
    if (finger.current !== event.pointerId) return;
    finger.current = null;
    point(type, event);
    // Its click comes at once, if it has one. A drag often has none, and the next may be a screen reader's.
    setTimeout(() => { if (finger.current === null) touched.current = false; }, 100);
  }

  function press(type: string) {
    if (!touched.current) tell(type);
    touched.current = false;
  }

  return (
    <div className="relative w-full" style={{ height: "min(22rem, 42svh)" }}>
      <button type="button" data-ouro-screen-node={node.id} aria-label={label} aria-describedby={`${node.id}-value`} disabled={over}
        className="absolute inset-0 touch-none select-none rounded-3xl outline-none [-webkit-touch-callout:none] focus-visible:ring-4 focus-visible:ring-ring"
        onPointerDown={down} onPointerMove={(event) => { if (finger.current === event.pointerId) point("move", event); }} onPointerUp={(event) => lift(event, "up")}
        onPointerCancel={(event) => lift(event, "lost")} onLostPointerCapture={(event) => lift(event, "lost")} onContextMenu={(event) => event.preventDefault()}
        onKeyDown={() => (touched.current = false)} onClick={() => press("chuck")} />
      <span id={`${node.id}-value`} className="sr-only">{value}</span>
      <canvas ref={canvas} aria-hidden className="pointer-events-none absolute max-w-none" style={{ inset: -spill, width: `calc(100% + ${2 * spill}px)`, height: `calc(100% + ${2 * spill}px)` }} />
      {over ? null : (
        <button type="button" onClick={() => tell("lob")}
          className="sr-only rounded-full bg-primary px-4 py-2 text-primary-foreground outline-none focus:not-sr-only focus:absolute focus:right-2 focus:top-2 focus:ring-4 focus:ring-ring">{lob}</button>
      )}
    </div>
  );
}
