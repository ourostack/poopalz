// /get: the one "get the app" link. It asks Apple whether the app is in the App Store, so it moves from TestFlight to
// the App Store by itself. Nothing here names an app: `app` is { bundleId, testflight, play, home, waitlist, invite }.

/** The App Store page once the app is live there, otherwise null. If Apple doesn't answer, the last page it gave us. */
export async function appStorePage(app) {
  const known = new Request(`https://known-app-store-page.invalid/${app.bundleId}`);
  const cache = globalThis.caches?.default;
  try {
    const res = await fetch(`https://itunes.apple.com/lookup?bundleId=${app.bundleId}`, {
      signal: AbortSignal.timeout(2000),
      cf: { cacheEverything: true, cacheTtlByStatus: { "200-299": 300, "300-599": 0 } },
    });
    if (!res.ok) throw new Error(`lookup answered ${res.status}`);
    const id = (await res.json()).results[0]?.trackId;
    if (!id) return null;
    const page = { id, url: `https://apps.apple.com/app/id${id}` };
    await cache?.put(known, Response.json(page, { headers: { "cache-control": "max-age=2592000" } }));
    return page;
  } catch (err) {
    console.warn("App Store lookup failed", err?.message);
    return (await (await cache?.match(known))?.json()) ?? null;
  }
}

/**
 * Sends each visitor to where they can get the app. `?invite=<code>` goes by the invite page first, whose button copies
 * the invite so it survives the install. `?go=1` is that button (or the home page's): straight to the store.
 */
export async function handleGet(request, app) {
  const { searchParams } = new URL(request.url);
  const agent = request.headers.get("user-agent") || "";
  const invite = /^[A-Za-z0-9_-]{1,64}$/.exec(searchParams.get("invite") ?? "")?.[0];
  return new Response(null, { status: 302, headers: { location: await target(), "cache-control": "no-store", vary: "user-agent" } });

  async function target() {
    if (/Android/i.test(agent)) {
      if (!app.play) return app.waitlist + (invite ? `?invite=${invite}` : "");
      return `https://play.google.com/store/apps/details?id=${app.play}` + (invite ? `&referrer=${encodeURIComponent(`invite=${invite}`)}` : "");
    }
    const go = searchParams.has("go");
    if (invite && !go) return app.invite + invite;
    if (go || /iPhone|iPad|iPod/.test(agent)) return (await appStorePage(app))?.url ?? app.testflight;
    return app.home;
  }
}
