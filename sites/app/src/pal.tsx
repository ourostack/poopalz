import type { OuroScreenPartProps } from "@/components/ouro/ouro-screen/ouro-screen";

const catalog = "../../../Poopalz/Resources/Assets.xcassets";
/** The iPhone app's own pictures. */
const art = import.meta.glob<string>("../../../Poopalz/Resources/Assets.xcassets/Pose*.imageset/*.svg", { query: "?url", import: "default", eager: true });
const heights = { sm: "h-[110px]", md: "h-[140px]", lg: "h-[200px]" };

/** `App.Pal` in pages/parts/App.Pal.json, as Poopalz/Design/PalArt.swift draws it. */
export function Pal({ node }: OuroScreenPartProps) {
  const { pose = "stand", size = "md", givesWay } = node.props as { pose?: string; size?: keyof typeof heights; givesWay?: boolean };
  const name = `Pose${pose[0]!.toUpperCase()}${pose.slice(1)}`;
  const picture = (file: string, shown: string) => (
    <img alt="" loading="lazy" src={art[`${catalog}/${name}.imageset/${file}.svg`]} className={`${heights[size]} max-w-full origin-bottom object-contain motion-safe:animate-[pal-idle_1.1s_ease-in-out_infinite_alternate] ${shown}`} />
  );
  return (
    <div aria-hidden className={`flex justify-center ${givesWay ? "[@media(max-height:43.74rem)]:hidden" : ""}`}>
      {picture(name, "dark:hidden")}
      {picture(`${name}-night`, "hidden dark:block")}
    </div>
  );
}
