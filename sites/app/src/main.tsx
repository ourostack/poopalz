import { StrictMode, useEffect, useRef, useState, useSyncExternalStore } from "react";
import { createRoot } from "react-dom/client";
import { OuroScreen, type OuroScreenProps } from "@/components/ouro/ouro-screen/ouro-screen";
import { PageSection, PageShell } from "@/components/ouro/page-shell/page-shell";
import { screenCatalog, type ComposedNode } from "@/lib/ouro/a2ui-core";
import { openBrain, type Brain } from "./brain";
import { DrawContext } from "./draw";
import { crashes } from "./kept";
import { components } from "./lists";
import parts from "../../../pages/parts/parts.json";
import "./index.css";

const catalog = screenCatalog(parts as unknown as Parameters<typeof screenCatalog>[0]);

function Screen(props: Pick<OuroScreenProps, "tree" | "onEvent">) {
  const screen = <OuroScreen catalog={catalog} components={components} onProblems={(problems) => console.error("problems", JSON.stringify(problems))} {...props} />;
  // It fills the window and has a bar and a main of its own.
  const isWhole = props.tree.component === "Screen.Page";
  const was = useRef(isWhole);
  useEffect(() => {
    if (was.current === isWhole) return;
    was.current = isWhole;
    // With or without the shell it's a new screen, and the button that was pressed went with the old one.
    if (document.activeElement !== document.body) return;
    const root = document.querySelector<HTMLElement>('[data-slot="ouro-screen"]');
    if (root) (root.tabIndex = -1, root.focus({ preventScroll: true }));
  }, [isWhole]);
  if (isWhole) return screen;
  return (
    <PageShell>
      <main>
        <PageSection>
          {screen}
        </PageSection>
      </main>
    </PageShell>
  );
}

/** A row's button doesn't say its id (ourostack/ouro-ui#8067), so this finds it by its place among the rows. */
function row(tree: ComposedNode, id: string) {
  const rows = (node: ComposedNode): string[] => [...(node.component === "Screen.Item" && node.props.pressable === true ? [node.id] : []), ...node.children.flatMap(rows)];
  const place = rows(tree).indexOf(id);
  return place < 0 ? undefined : document.querySelectorAll<HTMLElement>('[data-slot="item-select"]')[place];
}

function Pages({ brain }: { brain: Brain }) {
  const page = useSyncExternalStore(brain.onPage, brain.page);
  useEffect(() => {
    if (!page.focus) return;
    const part = document.querySelector<HTMLElement>(`[data-ouro-screen-node="${page.focus}"]`) ?? row(page.tree, page.focus);
    // A code is six boxes, and typing starts in the one Tab would reach.
    (part?.querySelector<HTMLElement>('[tabindex="0"]') ?? part)?.focus();
  }, [page]);
  const [said, setSaid] = useState("");
  useEffect(() => {
    const { say } = page;
    // The same words again are only read out if they've changed.
    if (say) setSaid((was) => (was === say ? `${say}\u00a0` : say));
  }, [page]);
  return (
    <DrawContext value={brain.draw}>
      <Screen tree={page.tree} onEvent={({ id, event, value }) => brain.tell({ type: "event", id, event, value }).tree} />
      <p role="status" className="sr-only">{said}</p>
    </DrawContext>
  );
}

/** What to show when the pages themselves can't run. */
function Trouble({ title, words, button, press }: { title: string; words: string; button: string; press: () => void }) {
  const tree: ComposedNode = {
    id: "trouble", component: "Stack", props: { gap: "large" }, children: [
      { id: "trouble-title", component: "Heading", props: { text: title, level: 1 }, children: [] },
      { id: "trouble-words", component: "Text", props: { text: words, tone: "muted" }, children: [] },
      { id: "trouble-button", component: "Screen.Button", props: { label: button, size: "lg" }, children: [] },
    ],
  };
  return <Screen tree={tree} onEvent={() => (press(), tree)} />;
}

async function open() {
  // Lockdown Mode takes WebAssembly away, and the pages are made of it.
  if (typeof WebAssembly === "undefined") {
    return <Trouble title="This browser can't open Poopalz" words="It's too old, or it's in Lockdown Mode. Try another browser, or get the iPhone app."
      button="Get the iPhone app" press={() => location.assign("https://poopalz.com/get")} />;
  }
  try {
    return <Pages brain={await openBrain(location.href)} />;
  } catch (error) {
    console.error(error);
    crashes.report(error);
    return <Trouble title="Poopalz didn't load" words="Check your connection, then try again." button="Try again" press={() => location.reload()} />;
  }
}

createRoot(document.getElementById("root")!).render(<StrictMode>{await open()}</StrictMode>);
