import { useLayoutEffect, useRef, useState } from "react";
import { UserRound } from "lucide-react";
import type { OuroScreenPartProps } from "@/components/ouro/ouro-screen/ouro-screen";

const gap = 6;

/** `App.Faces` in pages/parts/App.Faces.json, as Poopalz/Features/Play/WhosHere.swift draws it. */
export function Faces({ node }: OuroScreenPartProps) {
  const { label, seats, names, initials, hues, marks, asleep } = node.props as { label: string } & Record<"seats" | "names" | "initials" | "hues" | "marks" | "asleep", string[]>;
  const row = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(0);
  useLayoutEffect(() => {
    const measure = () => setWidth(row.current!.clientWidth);
    measure();
    const watch = new ResizeObserver(measure);
    watch.observe(row.current!);
    return () => watch.disconnect();
  }, []);

  const count = seats.length, named = count <= 5;
  const side = count > 8 ? 34 : named ? 46 : 38;
  // A few share the whole row, so there's room for their names.
  const cell = named ? Math.max(side, Math.min(110, (width + gap) / Math.max(1, count) - gap)) : side;
  const fits = Math.max(2, Math.floor((width + gap) / (cell + gap)));
  const shown = named || count <= fits ? count : fits - 1;

  return (
    <div data-ouro-screen-node={node.id} className="relative">
      <p className="sr-only">{label}</p>
      {/* As tall for thirty as for one. */}
      <div ref={row} aria-hidden className="flex h-[calc(50px+1rem)] items-start justify-center text-foreground" style={{ gap }}>
        {width > 0 && seats.slice(0, shown).map((seat, index) => (
          <div key={seat} className="flex shrink-0 flex-col items-center gap-0.5" style={{ width: cell }}>
            {/* Your name is under it when there's room. */}
            <Face side={side} inside={names[index] === "You" && !named ? "You" : initials[index]!} hue={`var(--avatar-${hues[index]})`} mark={marks[index]!} asleep={asleep.includes(seat)} />
            {named && <Name text={names[index]!} width={cell} />}
          </div>
        ))}
        {width > 0 && shown < count && <span className="grid shrink-0 place-items-center text-[0.8125rem] font-extrabold" style={{ width: side, height: side }}>+{count - shown}</span>}
      </div>
    </div>
  );
}

function Face({ side, inside, hue, mark, asleep }: { side: number; inside: string; hue: string; mark: string; asleep: boolean }) {
  const faded = asleep ? "opacity-50" : "";
  return (
    <div className="relative leading-none" style={{ width: side, height: side, fontSize: side * 0.36 }}>
      <div className={`grid size-full place-items-center rounded-full font-extrabold ${faded}`} style={{ background: `color-mix(in srgb, ${hue} 20%, var(--card))` }}>
        {inside || <UserRound fill="currentColor" size={side * 0.44} />}
      </div>
      <div className="absolute inset-0 rounded-full border-[3px]" style={{ borderColor: hue }} />
      <span className={`absolute ${faded}`} style={{ right: side * -0.16, bottom: side * -0.06 }}>{mark}</span>
      {asleep && <span className="absolute" style={{ right: side * -0.12, top: side * -0.1, fontSize: side * 0.34 }}>💤</span>}
    </div>
  );
}

/** One line, as small as 0.6 of its size before it's cut off. */
function Name({ text, width }: { text: string; width: number }) {
  const line = useRef<HTMLSpanElement>(null);
  useLayoutEffect(() => {
    const { style } = line.current!;
    style.fontSize = "";
    const { clientWidth, scrollWidth } = line.current!;
    if (scrollWidth > clientWidth) style.fontSize = `${Math.max(0.6, (clientWidth - 1) / scrollWidth)}em`;
  }, [text, width]);
  return <span className="w-full text-center text-xs leading-4 font-bold"><span ref={line} className="block truncate">{text}</span></span>;
}
