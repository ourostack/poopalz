# Sites

Two Cloudflare Workers with static assets. Hand-built HTML and CSS, no build step, no trackers.

| Site | Folder | What |
|---|---|---|
| poopalz.com | `com/` | The fun side: home, `/beta` (TestFlight invite box), `/p/<code>` (pal invites), `/support`. `/privacy` redirects to the .org. Also serves the Apple app-site-association file and `POST /api/beta`. |
| poopalz.org | `org/` | The health side: home, `/checkup`, `/45`, `/privacy` (the app's privacy policy), `/about`. Static only. |

Art comes from `brand/` (copy `brand/pals/*.svg` and `brand/wordmark/poopalz-wordmark.svg` into `*/public/img/` after changing them). The share images are rendered from `brand/og/*.html` at 1200x630.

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
