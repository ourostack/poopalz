import { StrictMode, useEffect, useSyncExternalStore } from "react";
import { createRoot } from "react-dom/client";
import { OuroScreen, type OuroScreenProps } from "@/components/ouro/ouro-screen/ouro-screen";
import { PageSection, PageShell } from "@/components/ouro/page-shell/page-shell";
import { screenCatalog, type ComposedNode } from "@/lib/ouro/a2ui-core";
import { openBrain, type Brain } from "./brain";
import { madeUp } from "./made-up";
import { keepUpToDate } from "./updates";
import "./index.css";

const catalog = screenCatalog();

const problems: OuroScreenProps["onProblems"] = (found) => console.error("problems", JSON.stringify(found));

function Screen({ above, ...props }: Pick<OuroScreenProps, "tree" | "onEvent"> & { above?: ComposedNode }) {
  return (
    <PageShell>
      <main>
        <PageSection>
          {above && <OuroScreen className="mb-8" catalog={catalog} tree={above} onEvent={() => above} onProblems={problems} />}
          <OuroScreen catalog={catalog} onProblems={problems} {...props} />
        </PageSection>
      </main>
    </PageShell>
  );
}

function Pages({ brain }: { brain: Brain }) {
  const page = useSyncExternalStore(brain.onPage, brain.page);
  useEffect(() => {
    if (!page.focus) return;
    const part = document.querySelector<HTMLElement>(`[data-ouro-screen-node="${page.focus}"]`);
    // A code is six boxes, and typing starts in the one Tab would reach.
    (part?.querySelector<HTMLElement>('[tabindex="0"]') ?? part)?.focus();
  }, [page]);
  return <Screen above={madeUp} tree={page.tree} onEvent={({ id, event, value }) => brain.tell({ type: "event", id, event, value }).tree} />;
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
    return <Trouble title="Poopalz didn't load" words="Check your connection, then try again." button="Try again" press={() => location.reload()} />;
  }
}

keepUpToDate();
createRoot(document.getElementById("root")!).render(<StrictMode>{await open()}</StrictMode>);
