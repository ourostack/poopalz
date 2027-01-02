import type { OuroScreenPartProps } from "@/components/ouro/ouro-screen/ouro-screen";

const fills = ["bg-[#5A3418] dark:bg-[#A86F45]", "bg-[#C8874A] dark:bg-[#E1B07F]", "bg-[#E8C9A0] dark:bg-[#7D5A40]"];

/** `App.FormMixes` in pages/parts/App.FormMixes.json, as `FormMixBar` in Poopalz/Features/Me/MeView.swift draws it. */
export function FormMixes({ node }: OuroScreenPartProps) {
  const { titles, mixes, words, forms } = node.props as Record<"titles" | "mixes" | "words" | "forms", string[]>;
  return (
    <div className="flex flex-col gap-3 text-xs text-muted-foreground">
      {titles.map((title, index) => (
        <div key={title} role="img" aria-label={words[index]} className="flex flex-col gap-1">
          <span className="font-semibold">{title}</span>
          <div className="flex h-3 gap-0.5 overflow-hidden rounded-full">
            {mixes[index]!.split(",").map((count, form) => Number(count) > 0 && <div key={form} className={`min-w-1.5 basis-0 ${fills[form]}`} style={{ flexGrow: Number(count) }} />)}
          </div>
        </div>
      ))}
      <div aria-hidden className="flex flex-wrap gap-x-3.5 gap-y-1">
        {forms.map((form, index) => (
          <span key={form} className="flex items-center gap-1">
            <span className={`size-2 rounded-full ${fills[index]}`} />
            {form}
          </span>
        ))}
      </div>
    </div>
  );
}
