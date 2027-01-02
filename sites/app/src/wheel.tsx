import { useEffect, useRef, useState, type CSSProperties, type KeyboardEvent, type PointerEvent } from "react";
import type { OuroScreenPartProps } from "@/components/ouro/ouro-screen/ouro-screen";
import { Bubble, PooWindow, usePoo } from "./poo";
import { angleOf, coast, follow, grab, nearestStop, onTop, release, stopFor, TURN, under, type Turning } from "./ouro-turn";

const cream = "#fcf5eb", teal = "#61afae", brown = "#71421d";
/** The ring's edges and the middle's, of the 200 from the centre that the wheel has. */
const outer = 188, inner = outer * 0.66, middle = 104;
const teardrop = "M61.1 -84.1A104 104 0 1 1 -61.1 -84.1C-30.6 -106.3 -11.6 -113.4 0.0 -130.0C11.6 -113.4 30.6 -106.3 61.1 -84.1Z";

/** How far along Turn's spring is after `time`, from 0 to 1. */
function spring(time: number) {
  const speed = (2 * Math.PI) / TURN.spring.response, fades = TURN.spring.damping * speed, swings = speed * Math.sqrt(1 - TURN.spring.damping ** 2);
  return 1 - Math.exp(-fades * time) * (Math.cos(swings * time) + (fades / swings) * Math.sin(swings * time));
}

function slice(width: number) {
  const half = (width * Math.PI) / 360, x = Math.sin(half), y = -Math.cos(half);
  return `M${-x * outer} ${y * outer}A${outer} ${outer} 0 0 1 ${x * outer} ${y * outer}L${x * inner} ${y * inner}A${inner} ${inner} 0 0 0 ${-x * inner} ${y * inner}Z`;
}

/** `App.Wheel` in pages/parts/App.Wheel.json, as Poopalz/Features/Wheel/PooWheel.swift turns and draws it. */
export function Wheel({ node, emit }: OuroScreenPartProps) {
  const { label, options, names, marks, tags, fills, chosen, action, prompt, poo: owner, alone, around } = node.props as Record<"options" | "names" | "marks" | "tags" | "fills", string[]> & Record<"label" | "chosen" | "action", string> & { prompt?: string; poo?: string; alone?: boolean; around?: string };
  const count = options.length;
  const [rotation, setRotation] = useState(() => stopFor(Math.max(0, options.indexOf(chosen)), 0, count));
  /** Where it's settling, which is already the one that's picked. */
  const [rest, setRest] = useState<number | null>(rotation);
  const at = useRef(rotation);
  const frame = useRef(0);
  const coasting = useRef(false);
  const finger = useRef<{ id: number; turning: Turning; x: number; y: number; moved: number } | null>(null);
  const pressed = useRef({ x: 0, y: 0, moved: 0, stopped: false });
  const keyStopped = useRef(false);
  const picked = useRef(chosen);
  /** What the app has been told and hasn't said back. */
  const told = useRef<string[]>([]);
  const top = onTop(rest ?? rotation, count);

  const turn = (to: number) => setRotation((at.current = to));
  /** The kind a ring turned this far is on. */
  const kindAt = (to: number) => options[onTop(to, count)]!;
  const poo = usePoo(owner, alone ?? false, around, (what) => emit("remember", { what }), () => kindAt(at.current));
  const still = () => matchMedia("(prefers-reduced-motion: reduce)").matches;

  function halt() {
    cancelAnimationFrame(frame.current);
    coasting.current = false;
  }

  /** Draws `to(seconds)` each frame for as long as it lasts. */
  function run(lasts: number, to: (time: number) => number, then: () => void) {
    const began = performance.now();
    const draw = (now: number) => {
      const time = (now - began) / 1000;
      if (time >= lasts) return then();
      turn(to(Math.max(0, time)));
      frame.current = requestAnimationFrame(draw);
    };
    frame.current = requestAnimationFrame(draw);
  }

  /** `means` it: the person chose this one, so with a prompt it's a pick even where the wheel already was. */
  function settle(to: number, { tells = true, means = false } = {}) {
    halt();
    const from = at.current, reduced = still();
    setRest(to);
    const option = kindAt(to);
    poo.settle(option);
    if (tells && option !== picked.current) told.current.push(option);
    if (tells && (option !== picked.current || (means && prompt))) emit("pick", { option });
    picked.current = option;
    run(reduced ? TURN.reducedFor : 1, (time) => from + (to - from) * (reduced ? 1 - (1 - time / TURN.reducedFor) ** 2 : spring(time)), () => turn(to));
  }

  const first = useRef(true);
  useEffect(() => {
    if (first.current) return void (first.current = false);
    const answered = told.current.indexOf(chosen);
    // An answer to an earlier turn doesn't turn it back.
    if (answered >= 0) return void told.current.splice(0, answered + 1);
    const index = options.indexOf(chosen);
    // The finger on it wins, and the app hears where it ends up.
    if (finger.current) return void (picked.current = chosen);
    if (index >= 0 && chosen !== picked.current) settle(stopFor(index, at.current, count), { tells: false });
  }, [chosen]);
  useEffect(() => halt, []);

  // A phone buzzes at each one it passes.
  const passed = useRef(top);
  useEffect(() => {
    if (passed.current !== top && navigator.userActivation?.hasBeenActive) navigator.vibrate?.(8);
    passed.current = top;
  }, [top]);

  function angle(event: PointerEvent) {
    const box = event.currentTarget.getBoundingClientRect();
    return angleOf(event.clientX - box.x - box.width / 2, event.clientY - box.y - box.height / 2);
  }

  function land(event: PointerEvent) {
    if (finger.current || event.button !== 0) return;
    event.currentTarget.setPointerCapture(event.pointerId);
    halt();
    poo.touch();
    setRest(null);
    finger.current = { id: event.pointerId, turning: grab(at.current, angle(event), event.timeStamp / 1000), x: event.clientX, y: event.clientY, moved: 0 };
  }

  function move(event: PointerEvent) {
    const held = finger.current;
    if (held?.id !== event.pointerId) return;
    held.turning = follow(held.turning, angle(event), event.timeStamp / 1000);
    held.moved = Math.max(held.moved, Math.hypot(event.clientX - held.x, event.clientY - held.y));
    const by = held.turning.rotation - at.current;
    turn(held.turning.rotation);
    poo.turn(kindAt(at.current), by, held.turning.speed);
  }

  function lift(event: PointerEvent) {
    const held = finger.current;
    if (held?.id !== event.pointerId) return;
    finger.current = null;
    if (held.moved < TURN.tapWithin) {
      // The gap round the middle is nobody's, and the nearest kind to it is anybody's guess.
      const { width, x, y } = event.currentTarget.getBoundingClientRect(), away = Math.hypot(event.clientX - x - width / 2, event.clientY - y - width / 2);
      if (away * 400 <= inner * width) return settle(nearestStop(at.current, count));
      return settle(stopFor(under(angle(event), at.current, count), at.current, count), { means: true });
    }
    const { rest, coastFor } = release(held.turning, event.timeStamp / 1000, count, still());
    if (!coastFor) return settle(rest, { means: true });
    coasting.current = true;
    const speed = Math.max(-TURN.fastest, Math.min(TURN.fastest, held.turning.speed));
    run(coastFor, (time) => {
      const to = coast(held.turning, time);
      poo.turn(kindAt(to), to - at.current, speed * TURN.friction ** time);
      return to;
    }, () => settle(rest, { means: true }));
  }

  function lose(event: PointerEvent) {
    if (finger.current?.id !== event.pointerId) return;
    finger.current = null;
    settle(nearestStop(at.current, count));
  }

  function key(event: KeyboardEvent) {
    const here = prompt ? top : undefined;
    const to = { Enter: here, " ": here, ArrowRight: top + 1, ArrowUp: top + 1, ArrowLeft: top - 1, ArrowDown: top - 1, Home: 0, End: count - 1 }[event.key];
    if (to === undefined || finger.current || event.altKey || event.ctrlKey || event.metaKey) return;
    event.preventDefault();
    poo.touch();
    settle(stopFor((to + count) % count, rest ?? at.current, count), { means: true });
  }

  /** Whether it was still going round. */
  function stop() {
    if (!coasting.current) return false;
    settle(nearestStop(at.current, count));
    return true;
  }

  function down(event: PointerEvent) {
    if (!event.isPrimary) return;
    event.currentTarget.setPointerCapture(event.pointerId);
    pressed.current = { x: event.clientX, y: event.clientY, moved: 0, stopped: stop() };
  }

  function slide(event: PointerEvent) {
    if (!event.isPrimary) return;
    const from = pressed.current;
    from.moved = Math.max(from.moved, Math.hypot(event.clientX - from.x, event.clientY - from.y));
  }

  /** There's no untelling them, so a finger that slid across it doesn't count, and a press that began while it was going round only stopped it. */
  function press(event: { detail: number }) {
    const stopped = event.detail ? pressed.current.stopped || pressed.current.moved > 20 : keyStopped.current;
    keyStopped.current = false;
    if (finger.current || stopped || stop()) return;
    emit("send");
  }

  const pressing = {
    "aria-label": prompt ?? `${action}, with ${tags[top]}`, onPointerDown: down, onPointerMove: slide, onClick: press,
    onKeyDown: (event: KeyboardEvent) => { if (!event.repeat && (event.key === "Enter" || event.key === " ")) keyStopped.current = stop(); },
  };
  const wide = 360 / count, out = (outer + inner) / 2;
  const order = options.map((_, index) => index).sort((a, b) => Number(a === top) - Number(b === top));
  const wheel = (
    <div className="@container relative mx-auto aspect-square w-full select-none" style={{ maxWidth: "min(25rem, 50svh)" }}>
      <div role="slider" tabIndex={0} data-ouro-screen-node={node.id} aria-label={label} aria-valuemin={1} aria-valuemax={count} aria-valuenow={top + 1} aria-valuetext={names[top]} aria-description={prompt && `Press Enter to pick ${names[top]}`}
        className="size-full touch-none cursor-grab rounded-full outline-none focus-visible:ring-4 focus-visible:ring-ring active:cursor-grabbing"
        onPointerDown={land} onPointerMove={move} onPointerUp={lift} onPointerCancel={lose} onLostPointerCapture={lose} onKeyDown={key}>
        <svg viewBox="-200 -200 400 400" aria-hidden className="size-full overflow-visible">
          <circle r={192} fill={cream} style={{ filter: "drop-shadow(0 6px 12px rgb(113 66 29 / 0.22))" }} />
          {order.map((index) => {
            const on = index === top, angle = index * wide + rotation;
            return (
              <g key={options[index]} transform={`rotate(${angle})`}>
                <path d={slice(wide)} fill={fills[index]} stroke={cream} strokeWidth={4} strokeLinejoin="round" className="transition-transform duration-150 motion-reduce:transition-none" style={{ transform: `scale(${on ? 1.055 : 1})` }} />
                <text transform={`translate(0 ${-out - (on ? 11 : 0)}) rotate(${-angle})`} fontSize={on ? 40.3 : 31} textAnchor="middle" dominantBaseline="central">{marks[index]}</text>
              </g>
            );
          })}
        </svg>
      </div>
      {owner !== undefined ? (
        <>
          <PooWindow poo={poo} />
          {/* Across the bottom of the window, so the rest of it is his to be poked in. */}
          <button type="button" {...pressing}
            className="absolute left-1/2 flex h-(--high) w-[42cqw] -translate-x-1/2 cursor-pointer touch-manipulation flex-col items-center justify-center rounded-full bg-[#71421d] leading-tight text-[#fcf5eb] outline-none transition-transform duration-150 focus-visible:ring-4 focus-visible:ring-ring active:scale-[0.97] motion-reduce:transition-none dark:bg-[#d9a272] dark:text-[#1e140e]"
            style={{ "--high": "clamp(44px, 14.25cqw, 50px)", top: "calc(80.75cqw - var(--high))", boxShadow: "0 3px 6px rgb(0 0 0 / 0.25)" } as CSSProperties}>
            <span className="font-extrabold" style={{ fontSize: "clamp(14px, 5.25cqw, 17px)" }}>{action}</span>
            <span className="font-bold" style={{ fontSize: "clamp(11px, 4cqw, 13px)" }}>{tags[top]}</span>
          </button>
        </>
      ) : (
        <button type="button" disabled={!!prompt} {...pressing}
          className="absolute inset-[24%] cursor-pointer touch-manipulation rounded-full outline-none transition-transform duration-150 focus-visible:ring-4 focus-visible:ring-ring active:scale-[0.97] disabled:cursor-default disabled:active:scale-100 motion-reduce:transition-none">
          <svg viewBox="-104 -104 208 208" aria-hidden className="pointer-events-none size-full overflow-visible" textAnchor="middle">
            <path d={teardrop} fill={teal} stroke={cream} strokeWidth={6} strokeLinejoin="round" style={{ filter: "drop-shadow(0 3px 6px rgb(0 0 0 / 0.18))" }} />
            <text y={prompt ? 0 : 14} fontSize={26} fontWeight={600} fill={brown} dominantBaseline="central">{prompt ?? tags[top]}</text>
            {!prompt && (
              <>
                <text y={-32} fontSize={48} dominantBaseline="central">{marks[top]}</text>
                <rect x={-action.length * 7 - 16} y={37} width={action.length * 14 + 32} height={32} rx={16} fill={cream} />
                <text y={53.5} fontSize={18} fontWeight={800} letterSpacing={1} fill={brown} dominantBaseline="central">{action.toUpperCase()}</text>
              </>
            )}
          </svg>
        </button>
      )}
    </div>
  );
  // On its own, so what he says stays over the wheel but goes under the page's bar.
  return owner === undefined ? wheel : <div className="isolate"><Bubble poo={poo} />{wheel}</div>;
}
