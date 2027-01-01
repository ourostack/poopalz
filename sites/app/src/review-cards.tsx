import { useEffect, useRef, useState, type KeyboardEvent } from "react";
import type { OuroScreenPartProps } from "@/components/ouro/ouro-screen/ouro-screen";

interface Card { mark: string; title: string; words: string; fill: string }

const still = () => matchMedia("(prefers-reduced-motion: reduce)").matches;
const cardShape = "min-h-[min(28rem,60svh)] w-full shrink-0 snap-center snap-always rounded-[2rem] p-6";

/** `App.ReviewCards` in pages/parts/App.ReviewCards.json, as Poopalz/Features/Me/ReviewSheet.swift draws it. */
export function ReviewCards({ node }: OuroScreenPartProps) {
  const { label, marks, titles, words, fills, footer, share, picture, places, private: kept, spotWords } = node.props as Record<"marks" | "titles" | "words" | "fills", string[]> & Record<"label" | "footer" | "share" | "picture", string> & { places?: string; private?: string; spotWords?: string[] };
  const cards = titles.map((title, index): Card => ({ title, mark: marks[index]!, words: words[index]!, fill: fills[index]! }));
  const names = places ? [...titles, places] : titles;
  const strip = useRef<HTMLDivElement>(null);
  const [shown, setShown] = useState(0);
  const card = cards[shown];

  // A browser shares only from the press itself, so the picture of the one that's showing is made before anybody presses.
  const [made, setMade] = useState<{ of: string; file: File } | null>(null);
  const of = card && JSON.stringify([card, footer, picture]);
  useEffect(() => {
    if (!card || !of) return;
    let current = true;
    draw(card, footer).then((blob) => current && setMade({ of, file: new File([blob], `${picture}.png`, { type: "image/png" }) }), (error: unknown) => console.error(error));
    return () => { current = false; };
  }, [of]);
  const file = made && made.of === of ? made.file : null;

  function go(index: number) {
    const to = strip.current?.children[index];
    if (to) strip.current!.scrollTo({ left: (to as HTMLElement).offsetLeft, behavior: still() ? "instant" : "smooth" });
  }

  function key(event: KeyboardEvent) {
    const to = { ArrowRight: shown + 1, ArrowLeft: shown - 1, Home: 0, End: names.length - 1 }[event.key];
    if (to === undefined || event.altKey || event.ctrlKey || event.metaKey) return;
    event.preventDefault();
    go(Math.min(names.length - 1, Math.max(0, to)));
  }

  return (
    <div className="flex flex-col gap-4">
      <div ref={strip} role="group" tabIndex={0} data-ouro-screen-node={node.id} aria-label={label} onKeyDown={key}
        onScroll={({ currentTarget: { scrollLeft, clientWidth } }) => setShown(Math.min(names.length - 1, Math.max(0, Math.round(scrollLeft / (clientWidth + 16)))))}
        className="relative flex snap-x snap-mandatory gap-4 overflow-x-auto rounded-[2rem] outline-none [scrollbar-width:none] focus-visible:ring-4 focus-visible:ring-ring">
        {cards.map(({ mark, title, words, fill }, index) => (
          <section key={index} className={`${cardShape} flex flex-col items-center justify-center gap-3.5 text-center text-white`} style={{ background: fill, textShadow: "0 1px 1.5px rgb(0 0 0 / 0.22)" }}>
            <span aria-hidden className="mt-auto text-8xl">{mark}</span>
            <h2 className="text-4xl font-extrabold text-balance">{title}</h2>
            <p className="text-xl font-semibold text-balance">{words}</p>
            <p className="mt-auto text-sm font-extrabold">{footer}</p>
          </section>
        ))}
        {places && (
          <section className={`${cardShape} flex flex-col justify-center gap-4 bg-card text-card-foreground`}>
            <h2 className="text-center text-2xl font-extrabold">{places}</h2>
            <ul className="flex flex-col gap-3">
              {spotWords?.map((place, index) => <li key={index} className="flex gap-3 font-semibold"><span aria-hidden>💩</span><span>{place}</span></li>)}
            </ul>
          </section>
        )}
      </div>
      {/* A mouse can't swipe, so the dots are buttons here. */}
      <div className="flex justify-center">
        {names.map((name, index) => (
          <button key={index} type="button" aria-label={name} aria-current={index === shown || undefined} onClick={() => go(index)} className="group grid size-6 cursor-pointer place-items-center rounded-full outline-none focus-visible:ring-2 focus-visible:ring-ring">
            <span className="size-2 rounded-full bg-primary/25 group-aria-[current]:bg-primary" />
          </button>
        ))}
      </div>
      {card ? (
        <button type="button" disabled={!file} onClick={() => file && void give(file, picture)} className="min-h-13 w-full cursor-pointer rounded-full bg-primary px-6 font-bold text-primary-foreground outline-none focus-visible:ring-4 focus-visible:ring-ring">{share}</button>
      ) : (
        <p className="flex min-h-13 items-center justify-center gap-1.5 text-sm font-semibold text-muted-foreground"><span aria-hidden>🔒</span><span>{kept}</span></p>
      )}
    </div>
  );
}

/** Hands it to the device's own share sheet, or saves it where a browser has none. */
async function give(file: File, title: string) {
  if (navigator.canShare?.({ files: [file] })) {
    try {
      return await navigator.share({ files: [file], title });
    } catch (error) {
      // They closed it again, or it's open already.
      if (error instanceof DOMException && ["AbortError", "InvalidStateError"].includes(error.name)) return;
      console.warn(error);
    }
  }
  const link = document.createElement("a");
  link.href = URL.createObjectURL(file);
  link.download = file.name;
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 60_000);
}

/** The card as a picture, 360 by 450 at three times the size, as today's app shares it. */
async function draw({ mark, title, words, fill }: Card, footer: string): Promise<Blob> {
  const canvas = document.createElement("canvas");
  [canvas.width, canvas.height] = [1080, 1350];
  const at = canvas.getContext("2d")!;
  at.scale(3, 3);
  at.fillStyle = fill;
  at.fillRect(0, 0, 360, 450);
  [at.fillStyle, at.textAlign, at.textBaseline] = ["#fff", "center", "middle"];
  const family = getComputedStyle(document.body).fontFamily;
  // A canvas doesn't wait for a font as a page does. Without one, the browser's own will do.
  await Promise.all([800, 600].map((weight) => document.fonts.load(`${weight} 20px ${family}`, title + words + footer))).catch(() => {});
  const look = (size: number, weight: number) => { at.font = `${weight} ${size}px ${family}`; };
  const lines = (text: string) => text.split(" ").reduce<string[]>((lines, word) => {
    const longer = lines.length ? `${lines.at(-1)} ${word}` : word;
    return lines.length && at.measureText(longer).width <= 312 ? [...lines.slice(0, -1), longer] : [...lines, word];
  }, []);
  const parts = ([[mark, 96, 400, 115], [title, 34, 800, 41], [words, 20, 600, 25]] as const).map(([text, size, weight, height]) => {
    look(size, weight);
    return { size, weight, height, lines: lines(text) };
  });
  let y = (450 - 24 - 16 - parts.reduce((sum, { height, lines }) => sum + height * lines.length, 28)) / 2 + 12;
  // A shadow is measured in the picture's own dots, so it's three times the card's.
  [at.shadowColor, at.shadowBlur, at.shadowOffsetY] = ["rgb(0 0 0 / 0.22)", 4.5, 3];
  for (const { size, weight, height, lines } of parts) {
    look(size, weight);
    for (const line of lines) {
      at.fillText(line, 180, y + height / 2);
      y += height;
    }
    y += 14;
  }
  look(13, 800);
  at.fillText(footer, 180, 450 - 24 - 8);
  return new Promise((done, failed) => canvas.toBlob((blob) => (blob ? done(blob) : failed(new Error("The picture came out empty"))), "image/png"));
}
