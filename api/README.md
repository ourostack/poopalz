# Poopalz API

The social backend: anonymous accounts, pals, drops, the feed, reactions and push. It runs as the Cloudflare Worker `poopalz-api` on D1 (database `poopalz`).

- Live: https://poopalz-api.mendelow-studio.workers.dev
- Planned: https://api.poopalz.com, once the poopalz.com zone is active (see `wrangler.toml`)

**Privacy rule:** a drop shares only its poo type. The API has no field for health details such as Bristol type, colour, blood or pain. `POST /v1/drops` refuses any field besides `type`, `to` and the outbox's `clientId` and `at`, so a client can't send one by mistake.

## Contract

All bodies are JSON. Errors look like `{"error":{"code":"...","message":"..."}}`. Every route except `POST /v1/accounts`, `GET /v1/handles/:handle`, `GET /v1/invites/:code` and `GET /health` needs `Authorization: Bearer <token>`. A missing or unknown token gets `401 unauthorized`.

| Route | Body | Success |
|---|---|---|
| `GET /health` | | `200 {ok:true}` |
| `POST /v1/accounts` | `{name, handle?}` (name 1 to 24 chars, trimmed) | `201 {id, token, name, handle, inviteCode}` |
| `GET /v1/me` | | `200 {id, name, handle, inviteCode, pooCount, palCount}` |
| `PATCH /v1/me` | `{name?, handle?}` | `200` with the same shape as `GET /v1/me` |
| `GET /v1/handles/:handle` | | `200 {handle, available, reason?, suggestion?}`. No token needed. `reason` is in words for a person; `suggestion` is a free handle near a taken one. |
| `GET /v1/invites/:code` | | `200 {from:{name,handle}}`. No token needed: who the invite is from. |
| `DELETE /v1/me` | | `200 {ok:true, deleted:true}`. Deletes the account, its devices, pal links, drops, the reactions on those drops and its own reactions. |
| `POST /v1/devices` | `{apnsToken, environment: "sandbox"\|"production"}` | `201 {device:{apnsToken, environment}}`. Upserts; an account can have several devices. |
| `DELETE /v1/devices/:apnsToken` | | `200 {ok:true}` |
| `POST /v1/pals` | `{inviteCode}` (any case) | `201 {pal:{id,name,handle,since}, created}`. Pals are mutual at once. Repeating it still returns 201, with `created:false`. The invite's owner gets a push. |
| `GET /v1/pals` | | `200 {pals:[{id,name,handle,since}]}`. `since` is when you became pals. |
| `DELETE /v1/pals/:id` | | `200 {ok:true}`. Removes the link in both directions. |
| `POST /v1/blocks` | `{id, report?}` | `201 {ok:true}`. Ends the pal link for good, and hides each other's drops. `report: true` sets `reported_at` for us to review. |
| `POST /v1/drops` | `{type, to, clientId?, at?}` | `201 {drop:{id, type, at, recipientCount}}`. Adds 1 to `pooCount`. `clientId` (8–64 of `A-Za-z0-9_-`) is the app's idempotency key, unique per account: a retry with the same one returns `200 {drop, duplicate:true}` with the original drop and sends nothing again. `at` is when it happened (an outbox send): up to a day old (`400 stale_drop` beyond), clamped to now if ahead. |
| `GET /v1/feed?before=<iso>&limit=50` | | `200 {items:[{id, from:{id,name,handle}, type, at, mine, reactions:[{from:{id,name}, emoji, at}]}], nextBefore}` |
| `POST /v1/drops/:id/reactions` | `{emoji}` | `201 {reaction:{dropId, from:{id,name}, emoji, at}}`. One reaction per person per drop; a new one replaces the old. |
| `DELETE /v1/drops/:id/reactions` | | `200 {ok:true}`. Removes your reaction. |

### Details

- **Token:** 32 random bytes, base64url (43 characters). The server stores only its SHA-256, so a lost token can't be recovered.
- **Handle:** yours to pick: 3 to 20 of `a-z 0-9 _ -`, starting and ending with a letter or number. Any case is accepted and stored lowercase, so handles are unique whatever the case. Reserved words and slurs are refused (`src/handles.ts`). Without one, the API makes a slug of the name plus a random suffix, for example `ari-7k2`, or `pal-xxx` when the name has no ASCII letters.
- **Invite code:** 8 characters from `a-z` and `2-9`, without look-alikes such as `l`, `o`, `0` and `1`. The invite link is `poopalz.com/p/<inviteCode>`.
- **Poo types:** `warning gassy baby perfect watery coffee pizza beer stanky giant spicy explosive goodOl`. These match `PooType` in PoopalzCore.
- **`to`:** either `"all"` (every current pal) or a non-empty array of pal ids. Any id that isn't your pal gets `400 not_a_pal`. `"all"` with no pals still logs the drop, with `recipientCount: 0`.
- **Feed:** shows your own drops plus drops sent to you, newest first. Someone who isn't a recipient never sees a drop, and a pal added later doesn't see earlier drops. The default `limit` is 50 and the maximum is 90. To get the next page, pass the response's `nextBefore` as `before`. It is `null` on the last page.
- **Reactions shown:** the dropper sees every reaction. A recipient sees reactions from the dropper, from themselves and from their own pals.
- **Reaction emoji:** 🙌 👏 😂 🤢 🫡 🔥 💪 🧻. A trailing U+FE0F is accepted and removed. You can react only to drops you can see; any other drop gets `404 drop_not_found`.
- **Rate limits (per hour, 429 `rate_limited` with `Retry-After`):**

  | Action | Per IP | Per account |
  |---|---|---|
  | Creating accounts | 20 | |
  | Drops | 300 | 60 |
  | Reactions | 1000 | 300 |
  | Adding pals, reading invites | 200 | 60 |
  | Checking handles | 600 | |
  | Changing your handle | | 10 |

- **Error codes:** `invalid_json`, `unexpected_field`, `invalid_name`, `invalid_handle`, `handle_taken`, `unauthorized`, `invalid_apns_token`, `invalid_environment`, `invalid_invite_code`, `invite_not_found`, `cannot_pal_self`, `invalid_type`, `invalid_to`, `not_a_pal`, `invalid_before`, `invalid_emoji`, `drop_not_found`, `rate_limited`, `not_found`, `method_not_allowed`, `internal`.

## Push

On a drop, each recipient's devices get a silly line for that poo type. For example, a stanky drop sends "Bada-Bing, Bada-Boom, Ari has cleared the room 😷💩". When someone reacts, the dropper gets "Sam 🙌 your 💩". The lines are in `src/push.ts`.

Each push goes to the APNs environment stored with its device token (`api.sandbox.push.apple.com` or `api.push.apple.com`). It uses HTTP/2 with an ES256 provider token signed with WebCrypto and reused for 40 minutes, `apns-topic: com.poopalz.app` and `apns-push-type: alert`. The payload carries `kind` (`drop`, `reaction` or `pal`) and, except for `pal`, `dropId` and `type` or `emoji`, so the app can route a tap.

Sending runs in `ctx.waitUntil`, so a failed push never fails the request. A token that APNs answers with 410, `BadDeviceToken` or `Unregistered` is deleted. If `APNS_KEY_P8` or `APNS_KEY_ID` is missing, push is skipped without an error.

## Develop

```sh
cd api
npm ci
npm test          # vitest inside workerd (@cloudflare/vitest-plugin), local D1 with migrations applied
npm run typecheck
npm run dev       # local worker on :8787
```

## Deploy

```sh
cd api
export CLOUDFLARE_ACCOUNT_ID=4b157323bc7b08c0f6b0dc9c23b1e2b1
npx wrangler d1 migrations apply poopalz --remote
npx wrangler deploy

# Secrets, set once:
vault-env ops/apple/apns/poopalz-push:password.secretFields.p8=P8 -- sh -c 'printf %s "$P8" | npx wrangler secret put APNS_KEY_P8'
printf HR6Z29AZ4T | npx wrangler secret put APNS_KEY_ID
printf 743GT2AJ24 | npx wrangler secret put APNS_TEAM_ID
```

To add a schema change, create `migrations/NNNN_name.sql` and apply it before you deploy the code that depends on it.
