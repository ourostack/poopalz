import type { ComposedNode } from "@/lib/ouro/a2ui-core";

/** Goes above every page until people sign in to their own log here (#512). */
export const madeUp: ComposedNode = {
  id: "made-up", component: "Text", children: [],
  props: { text: "This is a preview. The pals in here are made up, and it can't keep your log yet.", tone: "muted" },
};
