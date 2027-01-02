# Poopalz API

The social backend: accounts, sign-in, pals, drops, the feed, reactions and push. It runs as the Cloudflare Worker `poopalz-api` on D1 (database `poopalz`), with a Durable Object for each loo with somebody in it, and one for each sender whose pings are waiting for the database.

- Live: https://poopalz-api.mendelow-studio.workers.dev
- Planned: https://api.poopalz.com, once the poopalz.com zone is active (see `wrangler.toml`)

**Privacy rule:** a drop shares its poo type and what it says: a line of ours, or the sender's own words. The API has no field it can read for health details such as Bristol type, colour, blood or pain. The ones somebody shows a pal arrive locked for that pal's phone (`PUT /v1/drops/:id/details`). `POST /v1/drops` refuses any field besides `type`, `to`, `with`, `too` and `loo` (which loo it lands in, or which drop it answers), `line` and `words` (what the push says), `brewed` (the 🚨 this turned out to be), `day` (the date where you are), `earlier` (one they forgot, so nobody is told), and the outbox's `clientId` and `at`, so a client can't send one by mistake. The gut log itself is stored only as a blob the phones encrypted, whose key the API never sees ([LOG-FORMAT.md](LOG-FORMAT.md)). Never log the blob or its `keyId`.

## Contract

All bodies are JSON. Errors look like `{"error":{"code":"...","message":"..."}}`. Every route needs `Authorization: Bearer <token>` unless its row says otherwise. A missing or unknown token gets `401 unauthorized`.

| Route | Body | Success |
|---|---|---|
| `GET /health` (no token) | | `200 {ok:true, commit}`. `commit` is what is running, and is left out by a local Worker |
| `POST /v1/app/challenge` (no token) | | `201 {challenge, seconds}`. See [Is it the real app?](#is-it-the-real-app) |
| `POST /v1/app/keys` (no token) | `{key, challenge, attestation}` | `201 {ok:true}`, or `400 invalid_attestation` |
| `POST /v1/signin` | `{apple:{identityToken, nonce, code}}`, `{google:{idToken, nonce}}`, `{code, verifier}` or `{link, verifier}` | `200 {token, me}`, or `200 {proof, foundBy}` for someone new, to make an account with within an hour (`foundBy`: `phone` or `email`, whichever pals could find them by). No token needed. Send one if this phone has an account from before sign-in: the sign-in is added to it, or it joins the account that sign-in already opens, and the token you sent opens that one from then on. |
| `POST /v1/signin/code` (no token) | `{to, challenge}` | `202 {ok:true}`, the same whether or not there's an account. `to` is a phone number or an email address, however it was typed. An address gets an email with a six-digit code and `https://poopalz.com/signin#<link>`, or `https://app.poopalz.com/signin#<link>` when the web app asked; a US or Canadian number gets a text with the code. `400 invalid_contact` when it's neither, `400 cannot_text` for a number we can't text. |
| `POST /v1/signin/email` (no token) | `{email, challenge}` | `202 {ok:true}`, the same whether or not the address has an account. The same with only the link, for builds from before the one field. |
| `DELETE /v1/session` | | `200 {ok:true}`. Signs out this phone only. |
| `POST /v1/accounts` (no token) | `{name, handle?, proof, findable?}` (name 1 to 24 chars, trimmed) | `201 {id, token, name, handle, inviteCode, signIns, findable, byPhone, ideasCode, ideasNews, ideasPings}`. `findable` is "Let pals find me": the app shows it on when you join, and sends what you left it at. Left out, as older builds do, it's off. If this sign-in already has an account, as when the first answer never arrived, it's `401 proof_expired`, and signing in again opens that account. Without a `proof` it's `403 update_app`, which is what builds from before sign-in get. |
| `GET /v1/me` | | `200 {id, name, handle, inviteCode, pooCount, palCount, findable, byPhone, signIns, ideasCode, ideasNews, ideasPings}` (`signIns`: any of `apple`, `email`, `google`, `phone`; `byPhone`: `findable` counts their number; `ideasCode`: what the idea board knows them by, so it never goes to anybody else or in a log; `ideasNews`: where the board sends their news, kept out of logs too; `ideasPings`: whether they want pings about their ideas, on until they say) |
| `PATCH /v1/me` | `{name?, handle?, findable?, byPhone?, ideasPings?}` | `200` with the same shape as `GET /v1/me`. `findable` is "Let pals find me": people who have your number or email, and your pals' pals, can then see your name and handle. Your number counts only with `byPhone: true`, because older builds say it's by email only. |
| `GET /v1/handles/:handle` | | `200 {handle, available, reason?, suggestion?}`. No token needed. `reason` is in words for a person; `suggestion` is a free handle near a taken one. |
| `GET /v1/accounts/:id` | | `200 {exists}`. No token needed. A phone asks about someone who has signed out of it, and forgets what it kept for them once they're gone. |
| `GET /v1/invites/:code` | | `200 {from:{name,handle}}`. Who the invite is from. No token needed. With one, or with `?signedOut=1` when the app has none, it counts as opening an invite made for one person, and with a token not if it's your own, a pal's or across a block. |
| `DELETE /v1/me` | | `200 {ok:true, deleted:true}`. Deletes the account, its devices, encrypted log, pal links, drops, the reactions on those drops and its own reactions. Its ideas come down from the idea board too (`src/ideas.ts`), and if that's down, we ask again every hour until they have. |
| `GET /v1/log` | | `200 {log:{version, keyId, blob, updatedAt}}`, or `{log:null}` when nothing is backed up. |
| `PUT /v1/log` | `{baseVersion, keyId, blob, startOver?}` | `200 {version, updatedAt}`. `baseVersion` is the version you last read, or 0 for a first backup. `409 log_conflict` when another phone saved since, or the key differs. With `startOver: true` the key may differ: the version in `baseVersion` is swapped for this one. `413 log_too_big` over 1 MiB. `403 sign_in_first` for an account from before sign-in. |
| `DELETE /v1/log?version=<version>` | | `200 {ok:true}`. Deletes the backup only. `409 log_conflict` when a newer version is there. |
| `GET /v1/ideas/news` | | `200 {to}`. Where the app tells the idea board to send this account's news: its `ideasNews` while `ideasPings` is on and it has a phone we can tell, or null |
| `POST /v1/ideas/news` (no token) | `{to, kind, update}` from the idea board. `to` is somebody's `ideasNews`, `kind` is `answer` or `in` | `200 {ok}` once their phones are told, or when there's none to tell. `410` when nobody has that address, `503` when Apple or Google can't be reached, so it's sent again |
| `POST /v1/devices` | `{apnsToken, environment: "sandbox"\|"production"}`, `{fcmToken, keys: {p256dh, auth}}` from an Android phone, or `{subscription}` from a browser, which is its `PushSubscription` as JSON | `201 {device:{…}}`, with what was registered (a browser's `endpoint`). `400 invalid_keys` without keys we can lock its pushes with. Upserts; an account can have several devices. Sends the pushes the account missed. |
| `DELETE /v1/devices/:token` | the token, or a browser's `endpoint`, URL-encoded | `200 {ok:true}` |
| `POST /v1/invites` | `{toHash?}` | `201 {invite:{code,at,openedAt,joinedId,here}}`. A code for one person, used like `inviteCode`, so you can see when they open it and join. Only builds from before `/sent` send `toHash` here. |
| `POST /v1/invites/{code}/sent` | `{toHash?, toPhoneHash?}` | `{ok:true}`. Say it once the text has gone. `toPhoneHash` is the SHA-256 (hex) of the number, written like `+15550100123`, and `toHash` that of their trimmed, lower-case email: when that person signs up with either, your invite is waiting as a request. We keep an HMAC of each for 90 days at most. |
| `DELETE /v1/invites/:code` | | `200 {ok}`. That invite stops working. |
| `POST /v1/me/invite-code` | | `200` as `GET /v1/me`, with a new `inviteCode`. The old link stops working. |
| `POST /v1/requests` | `{handle}` | Asks someone to be your pal: `202 {asked:{name,handle}}`, or `201 {pal, created}` when they had asked you. They get a push. Someone blocked, or turned down before, gets the same `202` and nothing is sent. |
| `POST /v1/requests/:id/accept` | | `201 {pal, created}` (`:id` is who asked) |
| `DELETE /v1/requests/:id` | | `200 {ok}`. Turns them down. They aren't told, and asking again does nothing. |
| `POST /v1/pals` | `{inviteCode}` (any case) | `201 {pal:{id,name,handle,since}, created}`. Pals are mutual at once. Repeating it still returns 201, with `created:false`. The invite's owner gets a push. |
| `GET /v1/pals` | | `200 {pals:[{id,name,handle,since,muted,streak,best}], requests:[{id,name,handle}], invites:[{code,at,openedAt,joinedId,here}], asked:[{id,name,handle,since}], suggestions:[{id,name,handle,via}]}` (`here`: whoever it was emailed to has signed up and not said yes. `asked`: who you asked by handle in the last 30 days, `since` being when; a no or a block looks the same as no answer): your pals, when you became pals and your streak with each (below), who has asked you, the invites you made for one person, and up to 5 findable pals of your pals (`via` is a pal you share). |
| `POST /v1/pals/find` | `{hashes}` | `200 {found:[{hash,id,name,handle}]}`: which of up to 50 emails and +1 numbers (SHA-256, as above) belong to findable people. What you send is never stored. An account can look up 500 a day and an address 2,000, so nobody can run through every number. |
| `DELETE /v1/suggestions/:id` | | `200 {ok}`. Hides a suggestion for good. |
| `PATCH /v1/pals/:id` | `{muted}` | `200 {ok}`. No pushes from them while it's true. Their drops stay in the feed, and they aren't told. |
| `DELETE /v1/pals/:id` | | `200 {ok:true}`. Removes the link in both directions. |
| `POST /v1/blocks` | `{id, report?}` or `{loo, seat, report?}` | `201 {ok:true}`. For a pal, someone who asked to be one, or whoever has that `seat` in the loo you're in. Ends the pal link for good, and hides each other's drops. A seat held by a pal who didn't tell you they were going only keeps the two of you out of one loo: losing them from your pals would say who it was. `report: true` sets `reported_at` and emails support. |
| `POST /v1/events` (no token) | `{name, build}` | `202 {ok:true}`. Adds one to today's count of `name`, one of those in `src/telemetry.ts`. |
| `POST /v1/diagnostics` (no token) | a DiagnosticsKit report, or one from Android or the web (below) | `202 {ok:true}`. A crash or hang: where the code stopped, with no account or install ID. Kept 90 days. |
| `POST /v1/drops` | `{type, to, clientId?, at?, with?, too?, day?, loo?, line?, words?, brewed?, earlier?}` | `201 {drop:{id, type, at, recipientCount, words?, ourLine?}}`. Adds 1 to `pooCount`. `clientId` (8–64 of `A-Za-z0-9_-`) is the app's idempotency key, unique per account: a retry with the same one returns `200 {drop, duplicate:true}` with the original drop and sends nothing again. `at` is when it happened (an outbox send): up to a day old (`400 stale_drop` beyond), clamped to now if ahead. With `loo` too, as on a first try that was slow to start, it still goes in a loo. `loo` and `with` are below (`400 invalid_loo` and `invalid_with` for anything else). `too` is a drop in the feed you're answering with yours. `day` is the date where you are, `YYYY-MM-DD`, for streaks; one over a day from ours is ignored. `line` is which of our lines the sender saw; without it, any. `words` are their own instead, up to 100 characters: they go out under the sender's name and show in the feed. Slurs and longer ones are left behind, and the answer has no `words`; the poo always goes. `brewed` is your own 🚨 from the last day that this turned out to be: that drop changes kind and keeps its id, time, reactions and place in the loo, `to` may be empty, and only whoever answered it, or is in `to`, gets a push. If it isn't there, this is a new drop. `earlier: true` is one they forgot to send: `at` can be any time before now, it goes in the feeds at that time, and nobody gets a push. It has no line unless you send one, and `400 invalid_earlier` says it can't be a 🚨, answer another, go in a loo or do without `at`. |
| `PATCH /v1/drops/:id` | `{at}` | `200 {ok:true, at}`. Changes when a drop of yours was, for everybody, clamped to now if ahead. Nobody gets a push. What it counts for in a streak, and how long a pal has to answer it, stay as they were when you sent it. `404 drop_not_found` for anybody else's. |
| `DELETE /v1/drops/:id` | | `200 {ok:true}`, whether or not there was one. Deletes a drop of yours with its words, pictures, reactions, answers and details, takes you out of its loo, and takes 1 off `pooCount`. `:id` can be the `clientId` you sent it with. For two days, a send with either key gets `410 drop_deleted`. A push that has already gone out can't be taken back. |
| `GET /v1/drops/:id/play` | | `101`, a WebSocket to the loo of whoever dropped it (below), with `?loo=pals` or `?loo=anyone`, and `&back=<loo>` to come back to one. For them and the pals it went to. `404 drop_not_found` for anyone else, `409 not_there` when they've gone. With `&late=1`, a pal gets in for a day after that too, and with `&return=1` whoever dropped it goes back in without a new poo ([coming late](#coming-late)). `426 websocket_only` without an upgrade. |
| `GET /v1/waiting` | | `200 {visits:[{dropId, type, at, from:{id,name}, came, left, here, things:[{id, kind, emoji?, picture?}]}]}`. The pals who came late to a poo of yours and what they left, until you've been shown it. `at` is when the poo was, `came` when they came and `left` when they last came or chucked something. `here` says whether they're in that loo with you now, unless they're on a poo you weren't told about. |
| `POST /v1/waiting/seen` | `{visits:[{dropId, from, left, things?}]}` | `200 {ok:true}`. You've been shown these, with `from` their account ID, and `left` and `things` as they were given. What they left is deleted. If they've chucked more in since, that still waits, without those `things`. `400 invalid_visits` for anything else. |
| `DELETE /v1/drops/:id/play` | | `200 {ok:true}`. You flushed, whether or not your line got to say so. Does nothing unless you're still in a loo with that drop. |
| `GET /v1/feed?before=<iso>&limit=50` | | `200 {items:[{id, from:{id,name,handle}, type, at, mine, here, words?, ourLine?, reactions:[{from:{id,name}, emoji, picture?, at}]}], nextBefore}`. `words` are their own, or `ourLine` is the line of ours their pals were sent, with their name in it. A drop from before we kept lines has neither. `here`: whoever dropped it is still in their loo, and no block keeps you out of it. |
| `POST /v1/drops/:id/reactions` | `{emoji, thrown?}` or `{picture, thrown?}` | `201 {reaction:{dropId, from:{id,name}, emoji, at}}`. One reaction per person per drop; a new one replaces the old. One to your own drop gets the same answer, for older apps that still offer it, and isn't kept. A `picture` shows as 👀 on builds that don't know it. It falls into the loo the dropper is in; `thrown: true` says it has already been thrown from inside it. |
| `DELETE /v1/drops/:id/reactions` | | `200 {ok:true}`. Removes your reaction, and its picture. |
| `POST /v1/drops/:id/pictures` | a PNG, at most 256 by 256 and 200 KB | `201 {id}`. A genmoji, sticker or drawing about a drop you can see. Send the id as `picture` with a reaction, or on a thing thrown in the loo. One that is on no reaction goes after a day, or once it's been seen if a pal who [came late](#coming-late) left it. |
| `GET /v1/bowl` | | `{mine: [key], pals: {<pal id>: [key]}}`: the public keys that details are locked for (`src/bowl.ts`). |
| `PUT /v1/bowl/key` | `{key}`, an X25519 public key | `{ok}`. We keep your newest five. |
| `PUT /v1/drops/:id/details` | `{to: {<pal id>: {<key id>: blob}}}` | `{shown: [<pal id>]}`. Your private details of a drop of yours, locked on your phone for each pal who may see them. It replaces what was there, so `{}` takes them all back. Each pal gets one push for each drop, which says you shared some and never what. Pals who weren't told about the drop are left out. A pal's feed gives them theirs as `details`. |
| `GET /v1/pictures/:id` | | The PNG, for whoever sent it, and for their pals who dropped or were told about that drop. Anyone else gets `404 picture_not_found`. |

### Details

- **Token:** 32 random bytes, base64url (43 characters). The server stores only its SHA-256. A new phone signs in and gets its own token; the old one keeps working.
- **Sign-in link:** works once, for 15 minutes, and only with the secret (`verifier`) whose SHA-256 (`challenge`) the phone sent when asking. So a link someone else sends you does nothing. The part after `#` never reaches a server until the app posts it.
- **The web app:** pages on `https://app.poopalz.com` may call the API from a browser, and no other site's may (`src/web.ts`): a request a browser says came from any other page, by `Origin` or `Sec-Fetch-Site`, gets `403 other_site` before we send, keep or count anything. A phone app sends neither. The loo's socket is let through whatever it says, since it needs a token in a header and no page can put one there. The `Origin` a browser sends also picks where a sign-in email links, and whether it and a refused link talk about a browser or a phone. It only chooses between our own addresses and words, and is never copied into the email. Anything but a browser can fake it, so it proves nothing about who is asking.
- **Sign-in code:** six digits, sent with the link and stored in the same row, so using either spends both. Its hash is keyed with `CONTACT_PEPPER`, so a leaked database can't be searched for it. It needs the same `verifier`, and stops working after five wrong tries. Past 10 a day to an address, or 500 emailed in all, an email has only its link. All emails together stop at 20,000 a day.
- **Texts:** go through Twilio Verify, from Twilio's own registered numbers, with a key (`TWILIO_KEY_SID` and `TWILIO_KEY_SECRET`) that may only create and update verifications. The code is ours; Twilio delivers it and never checks it. At most 5 an hour and 10 a day to a number, 20 a day from an IP address and 300 a day in all. Twilio must approve the wording, so it's a template ID (`TWILIO_VERIFY_TEMPLATE`). The stock one carries only the code. To add the link and Safari's domain check, ask Twilio support for a template ending in `@poopalz.com #{{code}}`, then change the ID.
- **Sharing it:** the code is [app-services](https://github.com/ourostack/app-services), which any app of ours can use. `src/signin.ts` gives it Poopalz's settings and keeps what is only ours, such as joining an account from before sign-in. The API takes each version in `package.json`. The app takes one in `project.yml` when its Swift half changes.
- **One person, one account:** an address Apple verified, a Gmail or Google Workspace address Google verified, and an emailed link to the same address open the same account. A hidden Apple address matches only its own Apple sign-in.
- **Handle:** yours to pick: 3 to 20 of `a-z 0-9 _ -`, starting and ending with a letter or number. Any case is accepted and stored lowercase, so handles are unique whatever the case. Reserved words and slurs are refused (`src/handles.ts`). Without one, the API makes a slug of the name plus a random suffix, for example `ari-7k2`, or `pal-xxx` when the name has no ASCII letters.
- **Invite code:** 8 characters from `a-z` and `2-9`, without look-alikes such as `l`, `o`, `0` and `1`. The invite link is `poopalz.com/p/<inviteCode>`.
- **Poo types:** `warning gassy baby brick perfect watery coffee pizza beer stanky giant splash spicy explosive goodOl`. These match `PooType` in PoopalzCore. The first builds lose their whole feed over a kind they don't know, so `brick` and `splash` reach a phone as `goodOl` unless it sends `x-poopalz-kinds: any`, in the feed and in the loo. Newer builds send it, and show a kind they don't know as 💩.
- **`to`:** either `"all"` (every current pal) or a non-empty array of pal ids. Any id that isn't your pal gets `400 not_a_pal`. `"all"` with no pals still logs the drop, with `recipientCount: 0`.
- **Feed:** shows your own drops plus drops sent to you, newest first. Someone who isn't a recipient never sees a drop, and a pal added later doesn't see earlier drops. The default `limit` is 50 and the maximum is 90. To get the next page, pass the response's `nextBefore` as `before`, as it is: it's the last drop's time and id. It is `null` on the last page.
- **Reactions shown:** the dropper sees every reaction from somebody else. A recipient sees reactions from themselves and from their own pals. Nobody sees one the dropper left on their own, which older apps allowed.
- **Reaction emoji:** any one emoji. The app offers 🙌 👏 😂 🤢 🫡 🔥 💪 🧻 first; on those a trailing U+FE0F is removed. You can react only to drops you can see; any other drop gets `404 drop_not_found`.
- **Rate limits (per hour, 429 `rate_limited` with `Retry-After`):**

  | Action | Per IP | Per account |
  |---|---|---|
  | Creating accounts | 20 | |
  | Signing in | 100 | |
  | Asking for a sign-in link or code | 20, and 100 for an IPv6 /48 | 5 per phone number, or per email address from one IP. 30 per email address from everybody |
  | Challenges for the app's proof | 600 | |
  | The app's keys | 60 | |
  | Counts and crash reports | 300 | |
  | Drops | 300 | 60 |
  | Reactions | 1000 | 300 |
  | Going in to a loo | 2000 | 600 |
  | Adding pals, reading invites | 200 | 60 |
  | Checking handles | 600 | |
  | Checking an account still exists | 600 | |
  | Changing your handle | | 10 |
  | Backing up the log | 1000 | 300 |

- **Error codes:** `invalid_json`, `unexpected_field`, `invalid_name`, `invalid_handle`, `handle_taken`, `invalid_email`, `invalid_challenge`, `email_unavailable`, `email_failed`, `proof_expired`, `invalid_identity_token`, `invalid_nonce`, `invalid_issuer`, `invalid_audience`, `expired_identity_token`, `apple_unavailable`, `invalid_event`, `invalid_attestation`, `invalid_build`, `invalid_report`, `unauthorized`, `invalid_apns_token`, `invalid_environment`, `invalid_invite_code`, `invite_not_found`, `pal_not_found`, `request_not_found`, `cannot_pal_self`, `invalid_type`, `invalid_to`, `invalid_with`, `invalid_earlier`, `invalid_visits`, `not_a_pal`, `invalid_before`, `invalid_emoji`, `drop_not_found`, `not_there`, `websocket_only`, `log_conflict`, `log_too_big`, `sign_in_first`, `invalid_base_version`, `invalid_key_id`, `invalid_blob`, `rate_limited`, `not_found`, `method_not_allowed`, `internal`.


### Is it the real app?

A script can sign up as easily as a person, so the app shows it's real with Apple's [App Attest](https://developer.apple.com/documentation/devicecheck/validating-apps-that-connect-to-your-server). Both halves are in app-services: the server's, and `AppProofKit` for the app.

- **Once:** the phone makes a key, Apple vouches for it, and `POST /v1/app/keys` keeps it. It isn't tied to an account, keeps only the day it was last used, and goes 90 days after that.
- **Each time:** making an account, asking for a code, signing in and looking for pals carry `X-App-Proof`: base64 of `{key, challenge, assertion}`. The assertion signs the challenge, method, path and SHA-256 of the body in hex, a line each. A challenge lasts 10 minutes and works once.
- **Without one,** the header says why: `unsupported`, `unavailable`, `failed` or `late`. The app waits 1.5 seconds for a proof at most. A newer app adds how far it got and what stopped it, such as `failed attest_invalid_key`, and that is counted as `proof_why_failed_attest_invalid_key` too.
- **Nobody is refused yet.** Each request that works is counted, such as `proof_account_ok`, and `node scripts/how-its-going.mjs` shows them. A response with `X-App-Proof: unknown` tells the app to make a new key.

### Streaks

A streak belongs to two pals. It goes up once for each date one of them went and the other answered within two days: reacted, came in, or went too. If neither goes, it waits. Two dates running that nobody answered end it. A drop sent with `earlier` counts only if it was answered, as nobody was told of it to miss it, and changing a drop's time leaves its date alone. Only who answered which drop is stored (`answers`); the number is worked out on every read, so both phones get the same one. Everybody pooping in one loo shares the date of whoever opened it, so around midnight a pal outside that loo can miss a day. Two people in a loo count only if each told the other: a streak must never say that somebody who left you out is there.

## Loos

Pals who go at the same time sit in one loo, the pals they told can come in too, and everyone sees the same 💩 fly. `src/room.ts` has one `Room` (a Durable Object) per loo, and `src/loo.ts` finds the way there. The room decides who's in. It passes messages on and never works out where anything is: a touch is the whole thing with a version `(n, by)`, the highest wins on every phone, and each phone works out the flight from there (`Play.swift` in PoopalzCore). The sockets hibernate, so a quiet loo costs nothing.

- **Which one:** a drop sent with `loo` goes to the loo of a pal who told you and whom you told, if there is one: most people pooping, then the oldest. Otherwise it gets its own. A drop sent `with` a drop lands in the loo you came in to. The table `here` says who is where, but only suggests: the room has the last word, so two people who send at the same moment end up together.
- **Who never meets:** people who blocked each other, and people who aren't pals unless both apps sent `loo=anyone`, which an app only does once it has said that can happen. A loo holds 30.
- **How it ends:** somebody pooping is in until they flush (`bye`), which takes everything down the pan on every phone. When their connection goes, they're asleep and their place is kept for 10 minutes; a visitor's for 20 seconds. It closes when nobody pooping is left, unless somebody [came late](#coming-late).
- **What people see:** a name and a kind only for pals who were told. Anybody else is a seat number and a colour, with the pal they came through, if you know that pal.
- **Unpalling or blocking** somebody moves one of you out.
- **Pushes:** whoever is looking at that loo and was told gets none. Everybody else does. Its `liveDropId`, for older apps, is the drop that opened the loo, for people who were told about that one.
- **Older apps** send no `loo`. They hear the messages they know and leave when the first person does.
- **The 🚽:** the phone that threw one says how many it has got `in` so far, and the room adds everybody's up, so a retry never counts twice. Every 25 it flushes itself. A `splat` is one in somebody's face.
- **What's kept:** while a loo is open, who's in it and their score. What people throw is only stored when a pal [comes late](#coming-late). [Counts](#counts) say how it went, never who.
- **How it holds up:** `node scripts/full-loo.mjs` puts up to 30 fake phones in one.

### Coming late

A pal who taps the ping about a poo after the flush gets in anyway, whoever flushed gets a ping, and a tap on that takes them back in.

- **Who gets in:** a pal that poo went to, up to a day after it, if neither has blocked the other. If whoever dropped it is on a newer one they told this pal about, it's that loo. Otherwise it's one with nobody pooping in it who didn't tell them, shared with other late pals of theirs if those could share any loo. Nobody gets in late on a 🚨, from their own poo, or while that phone is still on its way in: they get `409 not_there`.
- **Which builds:** both sides have to ask with `late=1`. A pal is told that what they chuck in will be seen, so whoever flushed needs an app that shows it (`accounts.comes_back`, from the build they last went with). Everybody else gets what they got before.
- **What the late pal hears:** `hi` has `late`, the name of whoever flushed. When that pal is there, back or still going after all, their entry in `people` has `host: true`.
- **What's kept:** `late` has a row for each pal and poo: when they came, and up to ten of the things they chucked while whoever they came to see wasn't there. It goes when it's been shown (`POST /v1/waiting/seen`), and after a week if it never is. A visit that left nothing counts as seen once the two of them are in there together. The row itself stays for a day after they came, so the ping goes once. Blocking, unpalling, and deleting the poo or either account delete it. After blocking somebody whose name was hidden you stay pals, so theirs only stops being shown.
- **Going back in** is no poo: `hi` has `back: true` and no `drop`, nothing is counted for them, and no pal hears or sees it in the feed. They go to the late pal's loo, or to one of their own if that pal has gone. If they're on another poo by now, they stay in that loo.
- **The ping,** `late`, goes once for each pal and poo, up to an hour after the poo. It isn't sent about somebody they muted, or while they're on another poo or in there already. The next pal to come takes its place, and it names them all. A phone that's off for an hour never gets it.
- **Streaks:** coming late answers the poo, as coming in does. Going back in answers nothing.

## Counts

`node scripts/how-its-going.mjs` answers: does anybody come, is it fun, which toy, do they come back, where do they drop off, and what failed. It needs a `CLOUDFLARE_API_TOKEN` that can read the database.

`event_counts` holds a total for each day, build and name, and nothing about who. The room counts its own under build `api`: how many were in at once, how long people stayed and how much they chucked. The app sends the rest, unless that's turned off in Settings, on Me.

**A crash on Android or the web** has `platform` `android` or `web`, and its `exceptionType` is the error's type, such as `TypeError` or `java.lang.IllegalStateException`. Each of its `frames` has any of `function`, `file`, `line`, `column`, `offset` and `buildId`. Never send the error's own message, which can quote what somebody typed, or a page's address, which can hold an invite's code: so `file` is a name with no path, and `function` has no `/`, `#` or `: ` in it. `saysOnlyWhere` in `src/telemetry.ts` has the exact form. A report that doesn't fit gets `400` and isn't kept, so the app leaves out a line it doesn't know, puts `_` for a letter that isn't allowed, cuts a function to 300 letters, and sends at most 64 frames and 16,384 characters.

**PostHog gets some of the same totals,** so Poopalz can be read beside our other apps. This server sends them once the day is over, as `poopalz_count` events with a `name` and a `count`. PostHog never hears from a phone, so it gets no address, time or ID. `FOR_POSTHOG` in `src/telemetry.ts` is all it gets, and nothing about poos, loos or nudges belongs there: [the health data page](https://poopalz.org/health-privacy) promises to ask before a new company gets those.

**Whether it worked:** `did.drop-log.<worked, failed or cancelled>.<how long>` counts each time somebody logs a poo, such as `did.drop-log.worked.under_1s`. A 🚨 and what it turns into are two, so it adds up to more than `drop_logged`. One added later, from the log page, isn't counted. `worked` includes one logged while the phone is offline or this server doesn't answer, because it's saved and pals hear later. `failed` is one the phone couldn't save or this server refused to pass on, and `cancelled` one deleted on its way. Only rough times are kept, and PostHog doesn't get these.

**Trying things out:** each file in `experiments/` is one experiment, which the app reads too, and `try.<experiment>.<version>.<what>` is how it's counted. [app-services](https://github.com/ourostack/app-services#experiments) has the rules. Leave a file alone until its `to` day has passed, then `node scripts/read-experiment.mjs pooping-lines` says which versions people liked, which they didn't, or that it can't tell. Read from our own totals, because PostHog doesn't get them all.

**Coming back, without who:** the phone remembers the first day it used something (`ComingBack` in PoopalzCore). When that's used again in week 1, 2, 4 or 8, it says "somebody used the loo again in week 2", once, at least ten minutes later. Only a failing line is counted with the app's version: one that a single person still uses would say who. So a week's `again_w2_loo` compares with `first_loo` two weeks before.

## Push

On a drop, each recipient's devices get a silly line for that poo type. For example, a stanky drop sends "Bada-Bing, Bada-Boom, Ari has cleared the room 😷💩". When someone reacts, the dropper gets "Sam 🙌 your 💩", once however often they change it, and not while they're in the loo to see it fall in. The lines are in `lines.json` in PoopalzRules, which the app shows before you send: add to the end of a list, never in the middle. Every pal gets the line its sender picked, or the same random one when an app picks none. The drop keeps it (`our_line`), so rewording one changes no old poo, though an older app still shows its sender the old wording. Somebody's own words come under their name instead. The lines for reactions, pictures, new pals and asks are `NEWS` in `push.ts`, and can change without a build. `said` keeps the number of the last line somebody got of each of those kinds, so the same one never comes twice running: they work down the list.

One thing that happened makes one push. When a pal goes because you did, or sits down in the loo your phone has left, the title of their poo's push says they're going too. A pal who only comes to keep you company while your phone is away makes a `company` push (after you've flushed it's [`late`](#coming-late)), which the next one in replaces; nobody is named who you muted or can't see there, and nobody makes a second one by popping in and out. When a reaction, a visit to your poo or a poo that answers yours puts your streak up, the same push says so on a second line, unless it's a `late` one. When somebody signs up with an email address you invited, `signup` tells you without saying who, until they say yes. The first time an invite made for one person is opened, `opened` tells whoever made it, also without who: it counts when somebody taps Get Poopalz on its page or joins the Android list, which poopalz.com passes on through `Invites` in `src/index.ts`, and when the app asks who it's from. The website can't tell that a browser is yours, so tapping Get Poopalz on your own invite there counts. The link that anybody can use never does. `pushed_…` counts how many people each kind reached.

A push Apple or Google doesn't answer is tried again after 1, 3 and 6 seconds, and so is finding whose phones to tell. Every try carries the same `apns-collapse-id`, or the same `tag` inside the lock, so if an earlier one was taken after all, the next takes its place. After that it waits for the app to be opened, like anything a phone missed, and the catch-up carries the same id. Two days after it happened it's too old to be news: it's forgotten, and `missed_too_old` counts it. `apns-expiration`, or `ttl` for Android and browsers, says the same for a phone that's off.

When the database is down for longer than those tries, `notify` can't find whose phones to tell. `Unsent` (`src/unsent.ts`), a Durable Object for each sender with storage of its own, keeps the ping and tries every minute until the database is back, oldest first. It then leaves out whoever has since muted the sender, parted from them, answered the ask, had the details or the reaction taken back, or been told how a 🚨 ended. Words that were changed or taken away are replaced by one of our lines, and a reaction that was changed says the new one. After two days it gives up, and `missed_too_old` counts whoever it was still for. Company isn't kept, and nor is `late`, as what a late pal leaves waits by itself. A ping goes to `Unsent` only when nobody has been told yet. From there it's told like any other, and whoever has no phone that takes it waits in `missed`. If that can't be saved, `Unsent` keeps it for them and tries again.

Everybody told counts once, after the last try, by how it went: `told_reached`, `told_no_phone`, `told_refused` when Apple or Google should have taken it, or `told_no_answer`. Company in a loo isn't counted. The app says `pings_on`, `pings_off`, `pings_never_asked` or `pings_broken`, each at most once a day. The daily canary opens an issue for `pings_broken` and for `push_refused`, which is every push Apple or Google should have taken and didn't, company and catch-ups included; somebody having pings off is fine.

Each push goes to the APNs environment stored with its device token (`api.sandbox.push.apple.com` or `api.push.apple.com`). It uses HTTP/2 with an ES256 provider token signed with WebCrypto and reused for 40 minutes, `apns-topic: com.poopalz.app` and `apns-push-type: alert`. The payload carries `kind` (`drop`, `reaction` or `pal`) and, except for `pal`, `dropId` and `type` or `emoji`, or the code of an opened `invite`, so the app can route a tap.

Sending runs in `ctx.waitUntil`, so a failed push never fails the request. A token that APNs answers with 410, `BadDeviceToken` or `Unregistered` is deleted. Every push APNs accepts logs `apns: 200 <kind>`, without saying whose.

Android phones and browsers get the same pushes, locked so that whoever carries them can't read them (`src/lock.ts`, [RFC 8291](https://datatracker.ietf.org/doc/html/rfc8291)). Each registers with a public key and a secret it made, kept as `keys` in `devices`, and we keep none without. Inside the lock is the JSON an iPhone gets, and `tag`, which is what `apns-collapse-id` is there: a new one takes the place of one with the same `tag`. Outside are only the address, how long to keep it and that it's urgent. Nothing outside says which pushes belong together.

An Android phone gets its push through Firebase Cloud Messaging (`src/fcm.ts`), as a message with no notification and one piece of data, `locked`, in base64url. The app unlocks it and shows it, with `thread-id` (`drops`, `reactions` or `pals`) as the notification channel. Its token is in `devices` with `fcm` as the environment. `FCM_SERVICE_ACCOUNT` is the JSON key of a service account that may send for the Firebase project. Without it Android phones get nothing, what they miss waits in `missed`, and iPhones are unaffected. A phone Google says is gone (404 `UNREGISTERED`, or a 400 that blames the token) is deleted. Google also takes pushes for a phone that has notifications turned off, and it would count as reached, so the app registers only once they are allowed.

A browser gets its push from its maker's push service (`src/webpush.ts`): Google's for Chrome, Apple's for Safari, Mozilla's for Firefox or Microsoft's for Edge. We send to no other address. It's in `devices` with `web` as the environment. `WEB_PUSH_KEY` is a P-256 private key as a JWK. It signs each push, and a browser takes pushes only from the key it was given when somebody said yes, so changing it cuts off every browser until it registers again: delete the `web` rows in `devices` then, or each push to one counts as refused. We keep somebody's newest ten browsers. Without it browsers get nothing, and what they miss waits in `missed`. A browser its service says is gone (404 or 410) is deleted.

The daily canary (`scripts/canary.mjs push`) sends a silent push to the owner's phone with the token the app registered, and opens an issue unless Apple answers 200. Its repository secrets: `APNS_KEY_P8`, `APNS_KEY_ID`, `APNS_TEAM_ID` and `PUSH_CANARY_ACCOUNT` (an account id).

Everything one person does to another goes through `notify` (`src/context.ts`). When it reaches none of someone's phones, such as before they allow notifications, it's kept in `missed` for two days, one of each kind per person, and `POST /v1/devices` sends the newest three that are still true, keeping any that won't go. It forgets what's over by then, and says what has changed as it is now, by the same rules as `Unsent`. `test/social-push.test.ts` fails when a social event sends no push, or when a new route isn't listed there as sending one or staying quiet. Push to iPhones is skipped without an error when `APNS_KEY_P8` or `APNS_KEY_ID` is missing, to Android phones when `FCM_SERVICE_ACCOUNT` is, and to browsers when `WEB_PUSH_KEY` is.

## Before anything goes to Google

Google gets nothing until `FCM_SERVICE_ACCOUNT`, `WEB_PUSH_KEY` or `GOOGLE_CLIENT_ID` is set. The [privacy page](https://poopalz.org/privacy) says what it gets after that, and both privacy pages promise that people hear about a new company first. So don't add any of them until the page is live and this is true:

- **`FCM_SERVICE_ACCOUNT`:** every push to an Android phone is locked with a key from that phone ([RFC 8291](https://datatracker.ietf.org/doc/html/rfc8291)), ids and labels included, and a phone that registers without a key is refused. `src/fcm.ts` does this. The app also asks about notifications before Firebase starts, and the question says Google carries them and what it can see.
- **`WEB_PUSH_KEY`:** pushes to browsers are locked the same way, and go to Mozilla and Microsoft as well as Google and Apple. The privacy page has to name them, and the web app has to say so before it asks.
- **`GOOGLE_CLIENT_ID`:** the line under the Google button says Google will know you use Poopalz.

Then change `privacy-changes/google.md` to `Asked in the app: ` and where. People on iPhones need no notice, but only because of the lock: what they send a pal on Android goes through Google, which can't read it or tell who it's from.

## Mail, Apple and Google

Sign-in links go out through the `EMAIL` binding (Cloudflare Email Sending) from `EMAIL_FROM`. Without them, email sign-in answers `503 email_unavailable` and everything else works. With `APPLE_KEY_ID` and `APPLE_KEY_P8` set, deleting an account also revokes its Sign in with Apple; without them, each Apple sign-in logs an error.

An Android phone signs in with Google. `GOOGLE_CLIENT_ID` is the *web* client ID the app asks with, not the Android one. Without it, Google sign-in answers `503 google_unavailable`. An address opens an account that already has it only when it's Gmail or a Google Workspace address, because Google can't say who has any other address today.

Reports are emailed to `EMAIL_FROM`, like anyone else's mail to support. Email Routing on poopalz.com hands that address to this Worker's `email` handler, which tells `REPORTS_TO` (from `EMAIL_FROM`, with the writer in Reply-To) and forwards the original to `OWNER_EMAIL`, a secret that must be a verified Email Routing address. When either fails, the sender's server tries again. If a report's email is lost, the report isn't: `SELECT * FROM blocks WHERE reported_at IS NOT NULL`, until either account is deleted. Mail from `REPORTS_TO` itself goes only to the owner: to answer someone, write to their own address.

To look at a reported account, and to replace a name or handle that breaks the rules (`CLOUDFLARE_API_TOKEN` is `ops/cloudflare/poopalz-deploy-token` in the vault):

```sh
npx wrangler d1 execute poopalz --remote --command "SELECT name, handle FROM accounts WHERE id = '<reported id>'"
npx wrangler d1 execute poopalz --remote --command "UPDATE accounts SET name = 'Pal', handle = 'pal-' || lower(hex(randomblob(4))), muzzled = 1 WHERE id = '<reported id>'"
```

To take back what somebody wrote with their poos, and stop them writing more:

```sh
npx wrangler d1 execute poopalz --remote --command "UPDATE drops SET words = NULL WHERE from_id = '<reported id>'"
npx wrangler d1 execute poopalz --remote --command "DELETE FROM missed WHERE from_id = '<reported id>' AND kind = 'drop'"
npx wrangler d1 execute poopalz --remote --command "DELETE FROM pictures WHERE from_id = '<reported id>'"
npx wrangler d1 execute poopalz --remote --command "UPDATE accounts SET muzzled = 1 WHERE id = '<reported id>'"
```

The person keeps their account and pals. While `muzzled` is 1 their poos go out with our lines, they can't send pictures, and picking another name says to write to support. Set it back to 0 once they've asked for a decent one.

## Develop

```sh
cd api
npm ci
npm test          # vitest inside workerd (@cloudflare/vitest-plugin), local D1 with migrations applied
npm run typecheck
npm run dev       # local worker on :8787
```

### Two phones

A pull request that changes the app, this API or a check walks two people's first run on two simulators, against this Worker (`.github/workflows/two-phones.yml`), once its app tests have passed. Most pull requests have merged by then, so a walk that fails after that opens an issue. It films both phones in the loo: the films are in the run's `two-phones-Poopalz` artifact. GitHub's Macs can't receive a push, so there the walk checks what the app shows, and coming back to the app stands in for tapping the push. A change to who is told what, or when, also needs the walk with real pushes from Apple, on a physical Mac with a checkout of [ouro-ui-apple](https://github.com/ourostack/ouro-ui-apple) beside this one:

```sh
xcodegen generate && (cd api && npm ci)
vault-env ops/apple/apns/poopalz-push:password.secretFields.p8=P8 -- sh -c '
  export OURO_BACKEND_ENV="APNS_KEY_P8=$(printf %s "$P8" | tr "\n" " ")
APNS_KEY_ID=HR6Z29AZ4T"
  python3 -I ../ouro-ui-apple/scripts/two-phones.py run --push --status --project Poopalz.xcodeproj --scheme TwoPhones \
    --a PoopalzTwoPhones/TwoPhones/testInviter --b-command "node scripts/walk-joiner.mjs" \
    --backend "node scripts/walk-api.mjs" --backend-url "http://127.0.0.1:\$OURO_BACKEND_PORT/ready" --out build/two-phones'
```

That uses one simulator: `scripts/walk-joiner.mjs` plays the pal who joins, through the API, because two simulators at once can bring a Mac to a crawl. The result goes on the commit as "One phone, real pushes". `--boot-command` names a program to boot the simulator with, for a Mac that has its own; it must leave `com.apple.apsd` running, or no push can arrive.

A change to what a tapped push opens needs the pal's side with real pushes too: `--a PoopalzTwoPhones/TwoPhones/testPalComesInByPush --b-command "node scripts/walk-sender.mjs"`. A script plays the sender, and the pal taps in while the sender is there, again with the app closed, and once after they've gone, when the loo says so.

Finding a pal by number is a walk of its own, for a change to who can be found: `--a PoopalzTwoPhones/TwoPhones/testFinder --b PoopalzTwoPhones/TwoPhones/testFound`. One joins with only a number, and the other picks them from contacts. So is a pal with pings off, for a change to what the sender reads or how pings are turned on: `testSender` with `testPingsOff`. And so is a poo sent with no signal, for a change to what waits and when it goes: `testNoSignal` with `testGetsItAnyway`, run without the APNs key and `--push`, because then the backend stands in for Apple and counts the pings. A pal who comes too late, and the ping that brings the pooper back, are `testComesBack` with `testLatePal`, run the same way: the backend shows the ping on the simulator as the Worker sent it. One added from earlier, and a changed time, are `testForgetful` with `testPalOfForgetful`, for a change to streaks, times or who is pinged: the backend makes the first poo eight days older, so a streak could end. GitHub runs any of these by hand: `gh workflow run two-phones.yml --ref <branch> -f walk="testForgetful testPalOfForgetful"`. The backend cuts the phones off from the API and lets them back on, and its log says how long iOS took.

`scripts/walk-api.mjs` is the backend: this Worker with an empty database, the sign-in codes it emails and texts, and a relay to Apple's sandbox, or a stand-in for Apple when it has no key. The local runtime can't speak HTTP/2, so `APNS_RELAY` points pushes at that relay. It's never set in production.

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
