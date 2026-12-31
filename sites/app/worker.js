// Keeps one whole version of the app on the device, so it opens at once and without a connection. write-worker.mjs puts FILES,
// REDIRECTS and VERSION above this and writes the two as dist/sw.js, so each new build is a new worker.

const PAGE = "/signin"; // Any address answers with the page, except / and /index.html, which redirect.

async function fetchFile(path, hash) {
  // A build names these by what's in them, so one kept by the version before is the same file.
  const kept = path.startsWith("/assets/") && (await caches.match(path));
  if (kept) return kept;
  const answer = await fetch(path, { cache: "no-cache" });
  // A file that isn't there answers with the page and a 200, and a deploy can land halfway through this.
  const bytes = new Uint8Array(await crypto.subtle.digest("SHA-256", await answer.clone().arrayBuffer()));
  if (!answer.ok || btoa(String.fromCharCode(...bytes)) !== hash) throw new Error(`${path} isn't the one this version was built with.`);
  return answer;
}

async function install() {
  const files = await Promise.all(Object.entries(FILES).map(async ([path, hash]) => [path, await fetchFile(path, hash)]));
  const cache = await caches.open(VERSION);
  await Promise.all(files.map(([path, answer]) => cache.put(path, answer)));
  await skipWaiting();
}

async function activate() {
  // The version before stays, for a page of it that's still open.
  const others = (await caches.keys()).filter((name) => name !== VERSION);
  await Promise.all(others.slice(0, -1).map((name) => caches.delete(name)));
  await clients.claim();
}

async function answer(request, path) {
  const cache = await caches.open(VERSION);
  return (await cache.match(path)) ?? (await caches.match(path)) ?? fetch(request);
}

addEventListener("install", (event) => event.waitUntil(install()));
addEventListener("activate", (event) => event.waitUntil(activate()));
addEventListener("fetch", (event) => {
  const { request } = event;
  const { origin, pathname } = new URL(request.url);
  if (request.method !== "GET" || origin !== location.origin || pathname === "/version.txt") return;
  if (request.mode === "navigate" && !(pathname in FILES && pathname !== PAGE)) {
    const to = REDIRECTS[pathname];
    event.respondWith(to ? Response.redirect(to, 302) : answer(request, PAGE));
  } else if (pathname in FILES || pathname.startsWith("/assets/")) {
    event.respondWith(answer(request, pathname));
  }
});
