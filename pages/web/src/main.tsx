import { StrictMode, useEffect, useState } from "react";
import { createRoot } from "react-dom/client";
import { OuroScreen } from "@/components/ouro/ouro-screen/ouro-screen";
import { screenCatalog, type ComposedNode } from "@/lib/ouro/a2ui-core";
import { openBrain } from "./brain";
import "./index.css";

const catalog = screenCatalog();
const brain = await openBrain();
const first = brain.tell({ type: "start" });

function Pages() {
  const [tree, setTree] = useState<ComposedNode>(first);
  useEffect(() => brain.onWake(setTree), []);
  return (
    <main className="mx-auto max-w-xl p-4">
      <OuroScreen
        catalog={catalog}
        tree={tree}
        onEvent={({ id, event }) => {
          const next = brain.tell({ type: "event", id, event });
          setTree(next);
          return next;
        }}
        onProblems={(problems) => console.error("problems", JSON.stringify(problems))}
      />
    </main>
  );
}

createRoot(document.getElementById("root")!).render(<StrictMode><Pages /></StrictMode>);
