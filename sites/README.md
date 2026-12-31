# Sites

Two Cloudflare Workers with static assets, and the web app. The two websites' pages are [Astro](https://astro.build), built with [Ouro HX](https://ui.ouroboros.bot) into plain HTML and CSS, so no page loads React. No trackers.

The two websites are one npm package, here in `sites/`, built the way `astro.config.mjs` says. A page is `<site>/src/pages/<name>.astro`; files served as they are go in `<site>/public/`. `shared/` holds what the sites have in common: the page around every page (`layouts/Site.astro`: head, menu, footer), the look (`styles/brand.css`) and Ouro HX's components.

| Site | Folder | What |
|---|---|---|
| poopalz.com | `com/` | The fun side: home, `/get` (the one link to the app, from [get-the-app](https://github.com/ourostack/get-the-app)), `/beta` (TestFlight invite box), `/android` (the list for when it lands there), `/p/<code>` (a pal invite, naming who sent it: `src/invite.js`, with its preview picture at `/p/<code>/card.png`), `/support`. `/privacy` redirects to the .org. Also serves the Apple app-site-association file and `POST /api/beta`. |
| poopalz.org | `org/` | The health side: home, `/checkup`, `/45`, `/privacy` (the app's privacy policy), `/health-privacy` (the separate health data policy Washington and Nevada ask for), `/about`. Static only. |
| app.poopalz.com | `app/` | Poopalz in a browser, an npm package of its own: [Ouro UI](https://ui.ouroboros.bot)'s React screen drawing the pages in [`Packages/PoopalzPages`](../Packages/PoopalzPages), which are Swift built for the browser. `app/build.sh` builds it. It installs on a phone or a computer and opens without a connection (below). Nothing links to it and search engines are asked to leave it out, because it can't keep your log yet ([#512](https://github.com/ourostack/poopalz/issues/512)). |

All the art is Ari's own, copied from `brand/original/` (rebuild it there, then copy again):

| In `brand/original/` | In the sites |
|---|---|
| `svg/wordmark.svg`, `svg/wordmark-on-dark.svg` | `*/public/img/` (header, light and dark) |
| `svg/pal-wave.svg`, `svg/pal-sleepy.svg` | `*/public/img/` |
| `svg/pal-cheer.svg`, `svg/pals-high-five.svg` | `com/public/img/` (`/p/` and its preview picture) |
| `svg/pals-high-five.svg` | also inlined in `com/src/pages/index.astro`, with each pal and the high-five lines wrapped in `<g class="pal-l">`, `<g class="pal-r">` and `<g class="burst">` for the animation |
| `svg/favicon.svg` | `*/public/favicon.svg` |
| `png/apple-touch-icon-180.png` | `*/public/apple-touch-icon.png` |
| `png/og-pals-1200x630.png` | `*/public/og.png` |

Three kinds of picture come from elsewhere:

- `com/public/img/on-the-toilet*.webp`, the home page's hero, is Ari's 2016 drawing at 900, 1800 and 2500 wide. The original has a notification painted into it with a person's full name on it. Export from a copy with that notification painted out, at every width, because the page draws its own in HTML.
- `*/public/img/app/*.webp` are the real app, with made-up pals, by day and by night. **Nobody takes them, and git ignores them.** When a push to `main` changes the app, [`site-pictures.yml`](../.github/workflows/site-pictures.yml) photographs it, puts what changed on the branch `app-pictures` and deploys both sites. To see them on your machine, run `gh api -H 'Accept: application/vnd.github.raw' repos/ourostack/ouro-ui-apple/contents/scripts/site-pictures.sh | OURO_SITE_SHARED=sites/shared sh -s -- fetch app-pictures sites/com/public sites/org/public`. For a new picture, take it in `PoopalzUITests/SitePicturesUITests.swift` and merge that first, then show it on a page as `/img/app/<name>.webp`, with `<name>-night` for people whose device is dark. That test also checks what each picture's `alt` says is in it.
- `*/public/img/pose-*.svg` are the pals' poses from `brand/rig/svg`, some with a `-night` twin whose outline shows on the dark page. `com/public/img/qr-get.svg` opens `poopalz.com/get`.

Type: headings use Avenir Next, the face of the wordmark, which every iPhone and Mac has. Elsewhere they fall back to Figtree (self-hosted, OFL). Body text is Atkinson Hyperlegible Next, except its digits, which Figtree draws because Atkinson slashes every zero.

Animating SVG: an SVG element transforms from the viewBox's `0 0` by default, not its own middle. Give every animated SVG element `transform-box: fill-box` and an explicit `transform-origin` (the wheel disc turns on `center`; the pals and their high-five lines pivot on `50% 100%`). A CSS `transform` also replaces an element's `transform` attribute, so animate a wrapper `<g>` that has none.

## Layout and Ouro check

Ouro HX's files are in `shared/components/ouro/`, `shared/lib/` and `shared/styles/`. Don't edit them; Ouro Current moves them to each new release. Add one from `sites/` with `npx shadcn@latest add ourostack/ouro-ui/<name>#<tag>`. A site's own look goes in its `src/styles/site.css`, which never sets a side margin.

A line that's only true until an app is out carries `data-ouro-until="app-store"` or `data-ouro-until="google-play"`. The poopalz.com Worker takes it out once that store has Poopalz, so a page with one has to go through `livePage` in `com/src/index.js`.

CI's "Sites (Ouro check)" jobs serve each Worker with `wrangler dev` (so the `_headers` CSP applies) and run [Ouro check](https://ui.ouroboros.bot/docs/guardrails/#the-screen-check) on its pages at every screen size, light and dark. They fail on any finding the site's `ouro-check.json` doesn't waive with a reason; the reports are the `ouro-check-…` artifacts. The same jobs then open every page on narrow phones with text up to three times the usual size and fail if the header's logo is gone, cut off or covered, or a button runs off the screen (`.github/scripts/sites/large-text.mjs`; pictures in the `large-text-…` artifacts). Run Ouro check on a page you change before you open a pull request:

```sh
(cd sites && npm ci && npm run build:com && cd com && npx wrangler dev --port 8787) &
curl -fsSL https://ui.ouroboros.bot/check.sh | bash -s -- http://127.0.0.1:8787/ --config sites/com/ouro-check.json
```

## The installed web app

`app/worker.js` keeps one whole version of the web app on the device and opens that, connection or not. `app/write-worker.mjs` lists the build's files and their hashes in it, so every build that differs is a new version, and one whose files don't all match isn't used. Opening the app looks for a newer version and moves to it once it's all there, unless somebody has started using the page: then the next opening has it (`app/src/updates.ts`). `app/offline.mjs` tries all this in Chromium, Firefox and WebKit on each pull request, and on the live site after each deploy. `/version.txt` always comes from the server.

`app/public/icon-round-512.png` is the high-five pals (`brand/original/svg/pals-high-five.svg`) on the icon's cream, small enough for Android to cut to any shape. The other icons are `brand/original/png/AppIcon-1024.png`, resized. The line saying the pals are made up is `app/src/made-up.ts`.

## Deploy

```sh
cd sites && npm ci && npm test && npm run build
(cd com && npx wrangler deploy)
(cd org && npx wrangler deploy)
```

Both custom domains (apex and www) are attached by `routes` in each `wrangler.toml`.

The web app goes out by itself, with [`deploy-web-app.yml`](../.github/workflows/deploy-web-app.yml), because its pages need Swift to build.

## The beta box (`POST /api/beta`)

Takes `{ email }` and adds that address to the external TestFlight group "Poopalz Pals" of app 6849847138. It looks the group up on every request, so it answers "beta opens soon" until the group exists. It signs the App Store Connect JWT inside the Worker with WebCrypto (`com/src/asc.js`).

Secrets (set once, never commit them):

```sh
C="$HOME/Library/Application Support/AppleDistributionKit/app-store-connect/config.json"
node -e 'process.stdout.write(require(process.argv[1]).keyId)' "$C" | wrangler secret put ASC_KEY_ID
node -e 'process.stdout.write(require(process.argv[1]).issuerId)' "$C" | wrangler secret put ASC_ISSUER_ID
node -e 'const c=require(process.argv[1]);process.stdout.write(require("fs").readFileSync(c.privateKeyPath,"utf8"))' "$C" | wrangler secret put ASC_PRIVATE_KEY
```

Vars in `com/wrangler.toml`:

- `PUBLIC_TESTFLIGHT_URL`: the group's public link. The "On your iPhone? Join instantly" row stays hidden while it's empty.
- `TURNSTILE_SITEKEY`, plus a `TURNSTILE_SECRET` secret: these turn on Cloudflare Turnstile. While they're empty, abuse protection is the per-IP rate limit (5 a minute) and a honeypot field.

Tests: `cd sites && npm test` (node:test, mocked App Store Connect, plus a JWT signature check).

`overrides` in `package.json` gives `svgo`, which Astro brings in, fixed versions of `css-select`, `css-what` and `domutils`. `com/test/overrides.test.js` fails when `svgo` asks for them itself and the overrides can go.

`sites/com/public/fonts/gluten.woff2` stays only for the brand guide at `/brand`, which still shows Gluten. The site pages don't load it.
