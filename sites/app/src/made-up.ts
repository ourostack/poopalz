import type { ComposedNode } from "@/lib/ouro/a2ui-core";

/** Goes above every page until people sign in to their own log here (#512). */
export const madeUp: ComposedNode = {
  id: "made-up", component: "Text", children: [],
  props: { text: "This is a preview. You can sign in, but the pals are made up and your log isn't kept yet.", tone: "muted" },
};
