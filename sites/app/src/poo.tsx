import { useContext, useEffect, useRef, useState, type PointerEvent, type RefObject } from "react";
import { DrawContext } from "./draw";

/** The poo in the wheel, as `PooStage` in Packages/PoopalzPages has him. */
interface Poo {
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
  /** What the page should keep for him, when it's new. */
  keeps?: string;
  numbers: Float32Array;
}

const cream = "#fcf5eb";
/** The canvas's width, in the hundredths of the window's radius that he's drawn in, with room round the window for its frame. */
const room = 300;
/** The window's radius, of the 200 from the wheel's centre to its edge. */
const radius = 113;

interface OnStage {
  says: string;
  sayings: number;
  spoken: string;
  canvas: RefObject<HTMLCanvasElement | null>;
  tell(message: Record<string, unknown>): void;
  touch(): void;
  turn(kind: string, by: number, speed: number): void;
  /** It's coming to rest on this one. */
  settle(kind: string): void;
}

/** Keeps him going while he's on the screen. Without an `owner` there's nobody in the wheel, and nothing here does anything. */
export function usePoo(owner: string | undefined, isAlone: boolean, around: string | undefined, remember: (what: string) => void, kind: () => string): OnStage {
  const swift = useContext(DrawContext)!;
  const canvas = useRef<HTMLCanvasElement>(null);
  const [{ says, sayings, spoken }, setSaid] = useState({ says: "", sayings: 0, spoken: "Your poo." });
  const [keeps, setKeeps] = useState<string>();
  const isOn = useRef(false);
  const next = useRef<{ frame?: number; timer?: ReturnType<typeof setTimeout> }>({});
  const landing = useRef<{ kind: string; timer: ReturnType<typeof setTimeout> | undefined } | null>(null);
  const thumps = useRef<number | undefined>(undefined);
  /** What they're doing on the page now, and how he hears of it. */
  const latest = useRef(around);
  latest.current = around;
  const showing = useRef<(() => void) | null>(null);

  /** Tells him what happened, and gets how he is. */
  function ask(message: Record<string, unknown>): Poo {
    const { json, bytes: [numbers] } = swift("poo", { now: Date.now() / 1000, ...message });
    return { ...(JSON.parse(json) as Omit<Poo, "numbers">), numbers: new Float32Array(numbers!.buffer) };
  }

  function rest() {
    cancelAnimationFrame(next.current.frame ?? 0);
    clearTimeout(next.current.timer);
    next.current = {};
  }

  function take({ state, keeps }: Poo) {
    if (keeps !== undefined) setKeeps(keeps);
    setSaid((was) => (was.says === state.says && was.sayings === state.sayings && was.spoken === state.spoken ? was : state));
    if (thumps.current !== undefined && state.thumps > thumps.current && navigator.userActivation?.hasBeenActive) navigator.vibrate?.(12);
    thumps.current = state.thumps;
    return state.next;
  }

  function draw() {
    rest();
    if (!canvas.current || !isOn.current) return;
    const wide = canvas.current.clientWidth, pixels = Math.round(wide * devicePixelRatio);
    const poo = ask({ type: "frame", points: wide / room });
    if (canvas.current.width !== pixels) canvas.current.width = canvas.current.height = pixels;
    paint(canvas.current.getContext("2d")!, pixels / room, poo);
    const wait = take(poo);
    if (wait === undefined) return;
    if (wait === 0) next.current.frame = requestAnimationFrame(draw);
    else next.current.timer = setTimeout(draw, wait * 1000);
  }

  function tell(message: Record<string, unknown>) {
    if (!isOn.current) return;
    take(ask(message));
    rest();
    next.current.frame = requestAnimationFrame(draw);
  }

  function land() {
    if (!landing.current) return;
    clearTimeout(landing.current.timer);
    const { kind } = landing.current;
    landing.current = null;
    tell({ type: "land", kind });
  }

  useEffect(() => {
    if (owner === undefined) return;
    const reduced = matchMedia("(prefers-reduced-motion: reduce)");
    const show = () => {
      if (document.visibilityState !== "visible") return;
      isOn.current = true;
      tell({ type: "show", name: owner, kind: kind(), isAlone, isStill: reduced.matches, zone: new Date().getTimezoneOffset() * -60, around: latest.current });
    };
    showing.current = show;
    const leave = () => {
      // Gone mid-turn. The next one starts on the kind this was on.
      land();
      tell({ type: "gone" });
      rest();
      isOn.current = false;
    };
    const look = () => (document.visibilityState === "visible" ? show() : leave());
    // A resting one is drawn again at its new size.
    const sizes = new ResizeObserver(() => { if (isOn.current) draw(); });
    show();
    if (canvas.current) sizes.observe(canvas.current);
    reduced.addEventListener("change", show);
    document.addEventListener("visibilitychange", look);
    return () => {
      showing.current = null;
      leave();
      sizes.disconnect();
      reduced.removeEventListener("change", show);
      document.removeEventListener("visibilitychange", look);
    };
  }, [owner, isAlone]);
  useEffect(() => showing.current?.(), [around]);
  useEffect(() => { if (keeps !== undefined) remember(keeps); }, [keeps]);

  return {
    says, sayings, spoken, canvas, tell,
    touch: () => tell({ type: "touch" }),
    turn(kind, by, speed) {
      clearTimeout(landing.current?.timer);
      landing.current = { kind, timer: undefined };
      tell({ type: "turn", kind, by, speed });
    },
    settle(kind) {
      clearTimeout(landing.current?.timer);
      tell({ type: "turn", kind, by: 0, speed: 2 });
      landing.current = { kind, timer: setTimeout(land, 400) };
    },
  };
}

/** The window in the middle of the wheel, with him in it. Poke somebody, or pull them about. */
export function PooWindow({ poo }: { poo: OnStage }) {
  const finger = useRef<{ id: number; x: number; y: number; isPulling: boolean } | null>(null);
  // In very large text the page scrolls, and a swipe that starts on him has to scroll it. So he's poked, not pulled.
  const scrolls = parseFloat(getComputedStyle(document.documentElement).fontSize) > 24;

  /** Where a finger is, in hundredths of the window's radius from its middle. */
  function inside(event: PointerEvent) {
    const box = event.currentTarget.getBoundingClientRect(), each = box.width / 200;
    return { x: (event.clientX - box.x) / each - 100, y: (event.clientY - box.y) / each - 100, each };
  }

  function down(event: PointerEvent) {
    if (finger.current || event.button !== 0) return;
    event.currentTarget.setPointerCapture(event.pointerId);
    const { x, y } = inside(event);
    finger.current = { id: event.pointerId, x, y, isPulling: false };
    poo.tell({ type: "finger", x, y });
  }

  function move(event: PointerEvent) {
    const held = finger.current;
    if (held?.id !== event.pointerId) return;
    const { x, y, each } = inside(event), by = { x: x - held.x, y: y - held.y };
    if (!held.isPulling) {
      if (Math.hypot(by.x, by.y) * each <= 9 || scrolls) return;
      held.isPulling = true;
      poo.tell({ type: "grab", x: held.x, y: held.y });
    }
    poo.tell({ type: "pull", ...by });
  }

  function lift(event: PointerEvent, isLost = false) {
    const held = finger.current;
    if (held?.id !== event.pointerId) return;
    finger.current = null;
    if (held.isPulling) return poo.tell({ type: "letGo" });
    const { x, y } = inside(event);
    if (!isLost) poo.tell({ type: "poke", x, y });
  }

  return (
    <>
      <canvas ref={poo.canvas} aria-hidden className="pointer-events-none absolute top-1/2 left-1/2 aspect-square -translate-1/2" style={{ width: `${(room * radius) / 400}%` }} />
      <button type="button" aria-label={poo.spoken} aria-description="Poke"
        className="absolute cursor-pointer rounded-full outline-none focus-visible:ring-4 focus-visible:ring-ring"
        style={{ inset: `${(200 - radius) / 4}%`, touchAction: scrolls ? "pan-y" : "none" }}
        onPointerDown={down} onPointerMove={move} onPointerUp={lift} onPointerCancel={(event) => lift(event, true)} onLostPointerCapture={(event) => lift(event, true)}
        // A finger's poke is told as it lifts, and this is a key's or a screen reader's.
        onClick={(event) => { if (event.detail === 0) poo.tell({ type: "poke", x: 0, y: 20 }); }} />
    </>
  );
}

/** Words on two lines are as wide as the page, however short each line is. This fits the bubble round the longest. */
function hug(bubble: HTMLParagraphElement | null) {
  // A font that's still to come could be wider, and need a third line.
  if (!bubble?.firstChild || document.fonts.status !== "loaded") return;
  const words = document.createRange();
  words.selectNode(bubble.firstChild);
  // It's growing as it's measured, so this undoes that.
  const scale = bubble.offsetWidth / bubble.getBoundingClientRect().width;
  bubble.style.width = `${Math.ceil(words.getBoundingClientRect().width * scale) + 36}px`;
}

/** What he's saying, over the wheel and pointing down at him. The room for it is always two lines, so nothing moves as he talks. */
export function Bubble({ poo: { says, sayings } }: { poo: OnStage }) {
  return (
    <div className="pointer-events-none relative z-10 flex h-[calc(3rem+29px)] items-end justify-center pb-[11px]">
      {says && (
        <p key={sayings} ref={hug} className="relative max-w-full origin-bottom animate-in rounded-[22px] [corner-shape:round] bg-white px-[18px] py-[9px] text-center text-xl leading-6 font-extrabold text-balance text-[#441400] duration-200 fade-in zoom-in-[0.86] motion-reduce:animate-none dark:bg-[#fcf5eb]"
          style={{ filter: "drop-shadow(0 2px 6px rgb(0 0 0 / 0.13))" }}>
          {says}
          <svg viewBox="-11 0 22 12" aria-hidden className="absolute top-[calc(100%-1px)] left-1/2 h-3 w-[22px] -translate-x-1/2 fill-white dark:fill-[#fcf5eb]"><path d="M-11 0L0 12L11 0Z" /></svg>
        </p>
      )}
    </div>
  );
}

/** Draws what `PooStage.Pen` in Packages/PoopalzPages wrote, with `scale` pixels to each hundredth. */
function paint(context: CanvasRenderingContext2D, scale: number, { numbers, words }: Poo) {
  let at = 0;
  const next = () => numbers[at++]!;

  function color() {
    const hex = next(), opacity = next();
    return `rgb(${hex >> 16} ${(hex >> 8) & 255} ${hex & 255} / ${opacity})`;
  }

  function path() {
    const path = new Path2D();
    for (let left = next(); left > 0; left--) {
      const kind = next();
      if (kind === 0) path.moveTo(next(), next());
      else if (kind === 1) path.lineTo(next(), next());
      else if (kind === 2) path.bezierCurveTo(next(), next(), next(), next(), next(), next());
      else path.closePath();
    }
    return path;
  }

  function fill() {
    const kind = next();
    if (kind === 0) return;
    if (kind === 1) return color();
    const gradient = kind === 2 ? context.createLinearGradient(next(), next(), next(), next()) : (() => {
      const x = next(), y = next();
      return context.createRadialGradient(x, y, 0, x, y, next());
    })();
    for (let left = next(); left > 0; left--) gradient.addColorStop(next(), color());
    return gradient;
  }

  context.reset();
  context.translate(context.canvas.width / 2, context.canvas.height / 2);
  context.scale(scale, scale);
  context.lineCap = context.lineJoin = "round";
  context.textAlign = "center";
  context.textBaseline = "middle";
  if (!numbers.length) return;
  const window = path();
  context.strokeStyle = cream;
  context.lineWidth = 13;
  context.stroke(window);
  context.clip(window);
  context.fillStyle = color();
  context.fill(window);
  while (at < numbers.length) {
    const isWords = next() === 1;
    context.save();
    context.globalAlpha = next();
    context.transform(next(), next(), next(), next(), next(), next());
    if (isWords) {
      const text = words[next()]!;
      context.font = `900 ${next()}px "Avenir Next", "Figtree Variable", "Geist Variable", sans-serif`;
      context.fillStyle = color();
      if (next() === 1) {
        context.strokeStyle = color();
        context.lineWidth = next();
        context.strokeText(text, 0, 0);
      }
      context.fillText(text, 0, 0);
    } else {
      if (next() === 1) context.clip(path());
      const shape = path(), filling = fill();
      if (filling) {
        context.fillStyle = filling;
        context.fill(shape);
      }
      if (next() === 1) {
        context.strokeStyle = color();
        context.lineWidth = next();
        context.stroke(shape);
      }
    }
    context.restore();
  }
}
