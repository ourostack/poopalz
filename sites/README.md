# Sites

Two Cloudflare Workers with static assets. Plain HTML on Ouro UI's stylesheets, no build step, no trackers.

| Site | Folder | What |
|---|---|---|
| poopalz.com | `com/` | The fun side: home, `/get` (the one link to the app, from [get-the-app](https://github.com/ourostack/get-the-app)), `/beta` (TestFlight invite box), `/android` (the list for when it lands there), `/p/<code>` (a pal invite, naming who sent it: `src/invite.js`, with its preview picture at `/p/<code>/card.png`), `/support`. `/privacy` redirects to the .org. Also serves the Apple app-site-association file and `POST /api/beta`. |
| poopalz.org | `org/` | The health side: home, `/checkup`, `/45`, `/privacy` (the app's privacy policy), `/health-privacy` (the separate health data policy Washington and Nevada ask for), `/about`. Static only. |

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

## Layout and Ouro check

Both sites start from [Ouro UI's plain-HTML start](https://ui.ouroboros.bot/docs/installing/#start-a-new-app). `*/public/ouro/` holds its stylesheets: the page column, side margins, type sizes, header and buttons. Don't edit those files; Ouro Current moves them to each new release. A site's own look goes in its `public/brand.css`, which never sets a side margin.

CI's "Sites (Ouro check)" jobs serve each Worker with `wrangler dev` (so the `_headers` CSP applies) and run [Ouro check](https://ui.ouroboros.bot/docs/guardrails/#the-screen-check) on its pages at every screen size, light and dark. They fail on any finding the site's `ouro-check.json` doesn't waive with a reason; the reports are the `ouro-check-com` and `ouro-check-org` artifacts. Run it on a page you change before you open a pull request:

```sh
(cd sites/com && npx wrangler dev --port 8787) &
curl -fsSL https://ui.ouroboros.bot/check.sh | bash -s -- http://127.0.0.1:8787/ --config sites/com/ouro-check.json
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
