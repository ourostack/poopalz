import type { OuroScreenPartProps } from "@/components/ouro/ouro-screen/ouro-screen";

/** `App.Shapes` in pages/parts/App.Shapes.json: the shapes under How'd it go? */
export function Shapes({ node, emit }: OuroScreenPartProps) {
  const { label, options, names, drawings, chosen } = node.props as Record<"options" | "names" | "drawings", string[]> & { label: string; chosen?: string };
  return (
    <div role="group" aria-label={label} data-ouro-screen-node={node.id} tabIndex={-1} className="grid grid-cols-[repeat(auto-fit,minmax(2.625rem,1fr))] gap-1.5 outline-none">
      {options.map((option, index) => (
        <button key={option} type="button" aria-label={names[index]} aria-pressed={option === chosen} onClick={() => emit("pick", { option })}
          className="flex cursor-pointer touch-manipulation flex-col items-center gap-1 rounded-xl border-2 border-border bg-card py-2 text-sm font-semibold text-foreground outline-none transition-transform duration-150 focus-visible:ring-4 focus-visible:ring-ring active:scale-[0.97] aria-pressed:border-primary aria-pressed:bg-primary/20 motion-reduce:transition-none">
          <svg viewBox="0 0 42 32" aria-hidden className="w-full max-w-16 overflow-visible px-0.5 text-primary">
            <path d={drawings[index]} fill="currentColor" />
          </svg>
          <span aria-hidden>{option}</span>
        </button>
      ))}
    </div>
  );
}
