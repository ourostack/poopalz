# Sites

Two Cloudflare Workers with static assets. Hand-built HTML and CSS, no build step, no trackers.

| Site | Folder | What |
|---|---|---|
| poopalz.com | `com/` | The fun side: home, `/get` (the one link to the app: `src/get.js`), `/beta` (TestFlight invite box), `/android` (the list for when it lands there), `/p/<code>` (a pal invite, naming who sent it: `src/invite.js`, with its preview picture at `/p/<code>/card.png`), `/support`. `/privacy` redirects to the .org. Also serves the Apple app-site-association file and `POST /api/beta`. |
| poopalz.org | `org/` | The health side: home, `/checkup`, `/45`, `/privacy` (the app's privacy policy), `/about`. Static only. |

All the art is Ari's own, copied from `brand/original/` (rebuild it there, then copy again):

| In `brand/original/` | In the sites |
|---|---|
| `svg/wordmark.svg` | `*/public/img/wordmark.svg` (header) |
| `svg/pal-wave.svg`, `svg/pal-sleepy.svg` | `*/public/img/` |
| `svg/pal-cheer.svg`, `svg/pals-high-five.svg` | `com/public/img/` (beta box states, `/p/`) |
| `svg/pals-high-five.svg` | inlined in `com/public/index.html` as the hero, with each pal and the high-five lines wrapped in `<g class="pal-l">`, `<g class="pal-r">` and `<g class="burst">` for the animation |
| `svg/favicon.svg` | `*/public/favicon.svg` |
| `png/apple-touch-icon-180.png` | `*/public/apple-touch-icon.png` |
| `png/og-pals-1200x630.png` | `*/public/og.png` |
| `palette.json` `wheel` and `wheelCentre` | the wheel colours in `com/public/app.js` |

Type: headings use Avenir Next, the face of the wordmark, which every iPhone and Mac has. Elsewhere they fall back to Figtree (self-hosted, OFL). Body text is Atkinson Hyperlegible Next.

Animating SVG: an SVG element transforms from the viewBox's `0 0` by default, not its own middle. Give every animated SVG element `transform-box: fill-box` and an explicit `transform-origin` (the wheel disc turns on `center`; the pals and their high-five lines pivot on `50% 100%`). A CSS `transform` also replaces an element's `transform` attribute, so animate a wrapper `<g>` that has none.

## Ouro check

CI's "Sites (Ouro check)" job serves both Workers with `wrangler dev` (so the `_headers` CSP applies) and runs [Ouro check](https://ui.ouroboros.bot/docs/guardrails/#the-screen-check) on every page at 390x844 and 1440x900, light and dark. It fails on any finding that `com/ouro-check.json` or `org/ouro-check.json` doesn't waive with a reason; each run's report and close-ups are the `ouro-check-com` and `ouro-check-org` artifacts. `com/ouro-check.json` also lists the wheel's Spin button, so the check presses it.

The check lives in `check/` (Ouro UI's `ouro-check` item and the Ouro AX files it runs on, from the release `.github/ouro-hx-installed.json` records). Ouro Current moves it to each new Ouro UI release; don't edit those files. To run it locally:

```sh
cd sites/check && npm ci && npx playwright install chromium
(cd ../com && ../check/node_modules/.bin/wrangler dev --port 8787) &
node scripts/ouro/check/check.ts http://127.0.0.1:8787/ http://127.0.0.1:8787/beta --sizes 390x844,1440x900 --config ../com/ouro-check.json
```

## Deploy

```sh
cd sites/com && npm test && wrangler deploy
cd sites/org && wrangler deploy
```

Both custom domains (apex and www) are attached by `routes` in each `wrangler.toml`.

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

Tests: `cd sites/com && npm test` (node:test, mocked App Store Connect, plus a JWT signature check).

`sites/com/public/fonts/gluten.woff2` stays only for the brand guide at `/brand`, which still shows Gluten. The site pages don't load it.
