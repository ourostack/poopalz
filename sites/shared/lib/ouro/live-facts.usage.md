# settleHtml

Generated from the source beside it and installed with it, so the two match.

Settles a page's HTML against what is true now, as it is served or built, so nobody has to edit it when that changes. Served from a Worker, a page changes with its source. A built page changes at its next build, so build it on a schedule. Reach for it when a page says which version is out, or what is coming.

```tsx
import { settleHtml } from "@/lib/ouro/live-facts";

// A Cloudflare Worker. The page has <p data-ouro-until="app-store 1.2">Version 1.2 is on its way.</p>
// appStoreVersion comes from github.com/ourostack/get-the-app: false when it is not out, and the last version it saw, or null, when Apple does not answer.
const [page, version] = await Promise.all([env.ASSETS.fetch(request), appStoreVersion(app)]);
const html = settleHtml(await page.text(), { "app-store": version });
return new Response(html, { headers: { "content-type": "text/html; charset=utf-8" } });
```

On any element, `data-ouro-until="app-store 1.2"` keeps it until that version is out and then removes it, `data-ouro-since="app-store 1.2"` leaves it out until then, and `data-ouro-fact="app-store"` fills it with the value. Without a version (`data-ouro-until="app-store"`), the rule waits for the fact to be anything but `false`. When the source didn't answer (`null`), all three are left out, so the page never guesses.

Parameters (* is required):
- html*: string
- facts*: LiveFacts

Returns `string`.

```ts
type LiveFact = string | boolean | null;
type LiveFacts = Record<string, LiveFact>;
```

# since

Whether to show a line that is only true from when something happens. Gives the attributes to put on the line, or null before then, or when the source didn't answer. In a page that isn't React, write `data-ouro-since` on the line and use `settleHtml` instead.

```tsx
import { since } from "@/lib/ouro/live-facts";

const out = since("app-store 1.2", { "app-store": await appStoreVersion(app) });
return out && <p {...out}>Split a bill in one tap.</p>;
```

Parameters (* is required):
- rule*: string
- facts*: LiveFacts

Returns `{ "data-ouro-read": string } | null`.

```ts
type LiveFact = string | boolean | null;
type LiveFacts = Record<string, LiveFact>;
```

# until

Whether to show a line that is only true until something happens. Gives the attributes to put on the line, or null once it has happened, or when the source didn't answer. In a page that isn't React, write `data-ouro-until` on the line and use `settleHtml` instead.

```tsx
import { until } from "@/lib/ouro/live-facts";

const coming = until("app-store 1.2", { "app-store": await appStoreVersion(app) });
return coming && <p {...coming}>Version 1.2 is on its way to the App Store.</p>;
```

Parameters (* is required):
- rule*: string
- facts*: LiveFacts

Returns `{ "data-ouro-read": string } | null`.

```ts
type LiveFact = string | boolean | null;
type LiveFacts = Record<string, LiveFact>;
```
