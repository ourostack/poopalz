import type { OuroScreenPartProps } from "@/components/ouro/ouro-screen/ouro-screen";

/** `App.IdeaBoard` in pages/parts/App.IdeaBoard.json. Ouro UI has no board for the web yet (ourostack/ouro-ui#7360), so it says that. */
export function IdeaBoard({ node }: OuroScreenPartProps) {
  return <p data-ouro-screen-node={node.id} className="text-muted-foreground">{node.props.missing as string}</p>;
}
