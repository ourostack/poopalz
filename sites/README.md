# Sites

Two Cloudflare Workers with static assets. Plain HTML on Ouro UI, no build step, no trackers.

| Site | Folder | What |
|---|---|---|
| poopalz.com | `com/` | The fun side: home, `/beta` (TestFlight invite box), `/p/<code>` (pal invites), `/support`. `/privacy` redirects to the .org. Also serves the Apple app-site-association file and `POST /api/beta`. |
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

## Ouro UI

Both sites are built on [Ouro UI for plain pages](https://ui.ouroboros.bot/docs/installing/): `*/public/ouro/` holds its stylesheets, which give every page its column, side margins, type sizes, header and footer. Don't edit them; Ouro Current moves them to each new release. `*/public/brand.css` sets Poopalz's colours, fonts and column width as Ouro's tokens, then draws the few pieces only that site has. It sets no page margins.

Check a page before you open a pull request, at every screen size, light and dark:

```sh
(cd sites/com && npx wrangler dev --port 8787) &
curl -fsSL https://ui.ouroboros.bot/check.sh | bash -s -- http://127.0.0.1:8787/ --config sites/com/ouro-check.json
```

CI's "Sites (Ouro check)" jobs do the same for every page and fail on any finding; the report and close-ups are the `ouro-check-com` and `ouro-check-org` artifacts.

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
