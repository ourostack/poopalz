# The backed-up gut log

The iPhone, Android and web apps all read and write this, so a person can move between them. `test/log-vectors.json` holds examples that every platform's tests must pass. The shared Swift in `Packages/PoopalzLog` locks, opens, merges and saves it on Android and the web, and `locked` there holds the same log and details locked on each platform.

## The blob

`blob` is base64url, without padding, of these bytes in order:

1. one byte: `0x02` when an entry has a `type` that isn't one of the first 13 (`warning gassy baby perfect watery coffee pizza beer stanky giant spicy explosive goodOl`), otherwise `0x01`. The rest is the same. The first app only knows `0x01`, so it asks the person to update.
2. a new random 12-byte nonce for every save
3. the AES-256-GCM ciphertext of the log's JSON, compressed with raw DEFLATE (`.zlib` in Apple's Compression, `Deflater(level, true)` in Java)
4. the 16-byte tag

Parts 2 to 4 are what CryptoKit calls `combined`. The additional authenticated data is `poopalz.log.v1:<account id>`, so one account's blob never opens as another's.

**Any new field or notice needs a new first byte.** An older app would drop a field it doesn't know, or fail to read the log. A new `type` doesn't: show one you don't know as 💩, and save it as it was. `badges`, `noticed`, `ate`, `ateNote`, `shown`, `shownAt`, `movedAt`, `spot`, `bowl`, `forgot`, `earlierDrops` and `deletedDrops` are the exceptions: merging puts back what an older app dropped. An app never replaces a blob it can't open and read: it leaves the backup alone and asks the person to update.

## The key

The key is 32 random bytes. `keyId` is the first 16 hex characters of its SHA-256. It stays on the person's phones and in their own key store (iCloud Keychain, or Block Store when it is end-to-end encrypted). To move it by hand, show it as base64url without padding.

Keep it under both the account id and the `keyId`, save it before the first backup, and never write one key over another. Two phones can each make a key at once: the one whose save gets `409` uses the other's key.

## The log

```json
{"deleted": {"<entry id>": "…"}, "deletedDrops": {"<entry id>": ["…"]}, "bowl": {"at": "…", "pals": ["<account id>"]}, "forgot": "…", "entries": [{"at": "…", "ate": ["spicy"], "ateNote": "…", "badges": ["elbowThigh"], "bristol": 4, "dropID": "…", "earlierDrops": ["…"], "editedAt": "…", "id": "…", "movedAt": "…", "noticed": ["strained"], "notices": ["bloating"], "shown": ["<account id>"], "shownAt": "…", "spot": [51.51, -0.13], "type": "perfect"}]}
```

- `deleted`, `deletedDrops`, `bowl`, `forgot`, `badges`, `bristol`, `dropID`, `earlierDrops` and `editedAt` are left out when empty. `entries` are sorted by `at`, then `id`.
- `bristol` is 1 to 7. `type` is one of the API's poo types. `notices` are any of `blood black pale pain constipation diarrhea bloating cramps`; their order means nothing.
- `noticed` is any of `strained rushed unfinished`, plus names you don't know, which you keep. It's left out until the person says, and empty (`[]`) once they take it back, so a copy without one says nothing about it.
- `badges` are the names of badges that entry earned. Keep the ones you don't know. Their order means nothing, and adding one changes nothing else.
- `ate` is any of `spicy greasy dairy meat beans veg bread sweet coffee fizzy booze`, plus names you don't know, which you keep. `ateNote` is the same in the person's own words, and `shown` is the pals who can see the entry's details. Each is left out until the person says, and empty (`[]` or `""`) once they take it back, so a copy without one says nothing about it. Changing `shown` sets `shownAt` to now, or to 1 ms after its last `shownAt` if that is later, and isn't an edit.
- `movedAt` is when the person last changed `at`: now, or 1 ms after its last `movedAt` if that is later. Left out until they do.
- `spot` is roughly where, as latitude and longitude to two decimals, for people who turned that on. Leave it out when they haven't. Adding one isn't an edit.
- `forgot` is when they last had every place forgotten. No entry with an `at` up to then keeps a `spot`. Forgetting sets it to now, or to the newest entry with a `spot` if that is later, and edits no entry. Remembering where stays on only on a phone where it was turned on after `forgot`.
- `bowl` is the pals the person last picked for their inner bowl, and when.
- Ids are uppercase UUIDs. Dates are UTC with exactly three decimals, such as `2026-12-22T14:05:09.120Z`. Cut a time to milliseconds when you make it.
- Changing an entry's details, or its `at`, sets `editedAt` to now, or to 1 ms after its last `editedAt` if that is later. Setting `dropID` changes nothing else, unless it replaces a different one: then the old one goes in `earlierDrops`, and `editedAt` becomes 1 ms after its last `editedAt`, or after its `at` if it has none. It isn't set to now, so a drop that waited to be sent can't bring back an entry deleted meanwhile. One already in `earlierDrops` is never set again.
- Deleting an entry removes it and puts its id in `deleted` with the time: now, or its `editedAt` if that is later. Clearing the log does this to every entry.
- Deleting one entry by itself also puts its `dropID` and `earlierDrops` in `deletedDrops` under its id, or an empty list if it has none, and deletes those drops with `DELETE /v1/drops/:id`. Clearing the log doesn't: that leaves pals' feeds alone.

## Merging two copies

1. `deleted`: every id from both. For an id in both, the later time.
2. Entries: every id from both. For an id in both, the later `editedAt`; a missing one is oldest, and on a tie the server's copy stays. If the copy that stays has no `dropID`, or has one that's in the other's `earlierDrops`, take the other's `dropID` if it has one. Every other drop that either copy has, as `dropID` or in `earlierDrops`, goes in `earlierDrops`. Its `badges` are both copies' put together. If it has no `ate`, `ateNote`, `noticed` or `spot` and the other does, take that too. `shown` and `shownAt` come from the copy with the later `shownAt`, whichever was edited last; a missing one is oldest. `at` and `movedAt` come from the copy with the later `movedAt` in the same way, and when neither has one, `at` is the copy's that stays. For `bowl`, the later `at`, and the server's on a tie. For `forgot`, the later one; then take `spot` off every entry with an `at` up to it.
3. Drop an entry whose id is in `deleted`, unless its `editedAt` is later than that time.
4. `deletedDrops`: both copies' put together. If step 3 drops an entry whose id is in it, add that entry's `dropID` and `earlierDrops`. Delete any drop there that this phone's copy didn't have, and stop sending that entry if it was still waiting to go.

## Saving

Read, merge, then save with the version you read as `baseVersion`. On `409 log_conflict`, start again. When the save is done, merge what you saved into the log as it is now: the person may have logged a drop meanwhile.

- **A log belongs to one account.** Signing out leaves it on the phone, so never merge it into the next person's. A log from before the first sign-in belongs to the first account that signs in.
- **A phone without the key never replaces a backup.** When `GET /v1/log` returns a `keyId` this phone doesn't hold, don't make a new key. Keep the log on the phone, wait for the key store to bring the key, and offer to paste it from the other phone. Start over only after the person confirms that the backup will be gone.
- **Starting over swaps the backup in one save.** Read the backup again first, because it may have changed while you asked. If it's still the version the person was asked about and you still don't have its key, make a new key, keep it, and save this phone's log with it and `startOver: true`, with that version as `baseVersion`. Don't use `DELETE /v1/log` for this: another phone that looks in between turns its own backup off. After a `409`, or when the answer gets lost, read the backup once more. What you find, before or after, decides what happens:
  - **You have its key,** the new one or one that has arrived since: replace nothing more. Read, merge and save as usual, and backup stays on.
  - **It's a newer backup you can't open:** keep it, and ask the person again about that one.
  - **It's the same one, and the answer got lost:** the save may still land. Say it didn't get through, keep the new key in case it does, and let the person try again.
  - **There's none:** somebody stopped it. Don't make a new one. Say so, and leave backup off until the person turns it on.
  - **You can't read it:** say it didn't get through, and keep the new key, because the save may have landed.
- **A deleted backup stays deleted.** When this phone has seen a backup, even one it couldn't open or save over, and `GET /v1/log` returns null, somebody deleted it. Stop backing up until the person turns it on again. Once they do, the answer to anything asked before that changes nothing on this phone, not even the answer to an earlier Stop.
- **A save that lands after a Stop goes too.** When you hear that a save landed and backup is off by then, delete that version, however often backup went on and off meanwhile. When backup is on, leave it: the next read finds it and merges it as usual.
