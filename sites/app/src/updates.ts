const AWAY = 60 * 60_000;

/**
 * Keeps the app on this device (worker.js) and moves it to each new version. The page only reloads for one while nobody has
 * touched it, or once it's been away for an hour with nothing typed: somebody who left to read their sign-in code comes back
 * to where they were.
 */
export function keepUpToDate() {
  const workers = navigator.serviceWorker;
  // Firefox has none in a private window, and nothing but opening without a connection needs one.
  if (!import.meta.env.PROD || !workers) return;

  let touched = false;
  let left = Date.now();
  // The first worker a browser gets is this page's own version.
  let first = !workers.controller;
  let behind = false;
  const typed = () => [...document.querySelectorAll<HTMLInputElement | HTMLTextAreaElement>("input, textarea")].some((field) => field.value);
  const reload = () => behind && !touched && !typed() && location.reload();

  // A screen reader can press something with a click alone.
  for (const kind of ["pointerdown", "keydown", "input", "click"]) addEventListener(kind, () => (touched = true), { capture: true, passive: true });
  workers.addEventListener("controllerchange", () => {
    behind = !first;
    first = false;
    reload();
  });
  document.addEventListener("visibilitychange", () => {
    if (document.hidden) {
      left = Date.now();
      return;
    }
    if (Date.now() - left > AWAY) touched = false;
    reload();
    workers.getRegistration().then((registration) => registration?.update()).catch(console.warn);
  });
  workers.register("/sw.js").catch(console.warn);
}
