# What today's iPhone app keeps on a phone

When the shared pages take over from the app in [`Poopalz`](../Poopalz), nobody may lose anything ([#618](https://github.com/ourostack/poopalz/issues/618)). This is everything they have to find, under the name it has now. If you change what the app keeps, change this too: `KeptOnThePhoneTests` fails when a `poopalz.` setting isn't here. Nothing checks new files or Keychain items, so add those by hand.

"Shared pages" says whether [`OuroApp`](https://github.com/ourostack/ouro-ui-apple/tree/main/Sources/OuroApp), which runs them on an iPhone, can open a thing as it is.

- **Yes:** the bytes, under their own name. The rules for what's in them are still in `PoopalzCore`.
- **Once told where:** the same, after the app has said where the thing is when it makes its store. `SavedSetsBothWaysTests` shows how.
- **No:** it can't reach it.

A date is written in one of two ways, except in `diagnostics.json`. **Text dates** are UTC with exactly three decimals, such as `2026-12-22T14:05:09.120Z` (`JSONEncoder.poopalz`). **Number dates** are seconds since 1 January 2001, UTC (a plain `JSONEncoder`).

## Files

All in `Library/Application Support/Poopalz/`. The folder is marked to stay out of the phone's backup, because App Review doesn't allow health data in iCloud, and that mark has to stay.

| Name | What it is | Format | Read by | Shared pages |
| --- | --- | --- | --- | --- |
| `gut-log.json` | The private log of the account in `poopalz.logOwner`, the first to sign in here. Before anybody has, nobody's. | `GutLog`, as in [LOG-FORMAT.md](../api/LOG-FORMAT.md#the-log), text dates | `SavedLog`, `GutLogFile` | Yes |
| `gut-log-<account id>.json` | Everybody else's log. **The owner of `gut-log.json` can have one too:** builds up to 27 could leave their log here, and today's app joins the two when they sign in. | The same | The same. It finds them by listing the folder. | Yes |
| `loose-gut-log.json` | Poos logged while nobody was signed in, once `gut-log.json` was somebody's | The same | The same | Yes |
| `<any of those>.damaged-<UUID>` | A log that couldn't be read, moved aside so it's never written over | Whatever was there | Nothing reads it. It goes when its log is deleted. | Only to delete it, with its log |
| `outbox-<account id>.json` | Drops one account hasn't sent yet | `Outbox`: `items` of `OutboxDrop`, text dates | `OutboxFile`. It finds them by listing the folder. | Yes, if the account is known |
| `outbox.json` | The same for nobody yet, or from a build that kept one for the whole phone. It joins the next person's. | The same | `OutboxFile` | Yes |
| `pictures/<log entry id>.jpg` | The private picture of one poo, at most 1600 pixels on its longest side. iOS keeps it locked while the phone is. | JPEG | `PrivatePictures` | Yes. Without `protectFiles(in: "pictures")`, one it saves is open after the first unlock, which is weaker. |
| `diagnostics.json` | Up to 50 crash and hang reports that haven't been sent | A list of `DiagnosticsReport`, from app-services. Its times are text without decimals, such as `2026-12-22T14:05:09Z`. | `Telemetry` | Yes |

The export for a doctor is made in `tmp/export/` and isn't needed again.

## Keychain

| Service | Account | What it is | Kept where | Read by | Shared pages |
| --- | --- | --- | --- | --- | --- |
| `com.poopalz.app` | `api-token` | What says who you are to our server, as UTF-8 text | This phone only | `KeychainTokenStore` | Yes |
| `com.poopalz.app.log-key` | `<account id>.<key id>` | The key to a backed-up log: 32 bytes | iCloud Keychain, so a new phone gets it | `LogBackup` | Once told where: `keepKeys(startingWith: "log-key/", inService: "com.poopalz.app.log-key", synced: true)`. The shared pages then call it `log-key/<account id>.<key id>`. |
| `com.poopalz.app.log-key` | `<account id>.bowl.<key id>` | The private key that opens what an inner-bowl pal shows you: 32 bytes | iCloud Keychain | `InnerBowl` | Once told where, the same |

All three can be read after the first unlock. **Losing a log key can lose the log for good:** with a new phone and no key, the backup can't be opened.

## Settings

In the app's own `UserDefaults`. The shared pages can open them once told where, with `keepSettingsInUserDefaults()`. **Without it they find none of these**, because `OuroApp` keeps its settings in files of its own. A setting named "for each account" ends in a dot and the account's id. Where nobody has signed in yet, some end in just the dot.

### Whose things these are

Lose one of these and somebody's log can open for the wrong person, or for nobody.

| Name | What it is | Format |
| --- | --- | --- |
| `poopalz.account` | Who is signed in | JSON `Account` as data, without `ideasCode` |
| `poopalz.logOwner` | Whose `gut-log.json` is | Text, an account id |
| `poopalz.lastHere` | Whose log was open last. Empty for nobody's. | Text |
| `poopalz.looseOwner` | Who `loose-gut-log.json` is going to, until it's all in theirs | Text |
| `poopalz.usedAnotherAPI` | A developer ran this app on another server, so a "no such account" isn't proof enough to erase a log | Yes or no |

### Backup

| Name | What it is | Format |
| --- | --- | --- |
| `poopalz.backup.<account id>` | Whether it's on, which key it uses, and the last version seen | JSON as data, number dates: `keyID`, `version`, `off`, `deleting`, `failingSince`. All but `off` can be missing. |
| `poopalz.bowl.<account id>` | The ids of the inner-bowl keys this phone made | List of text |

### Waiting to reach our server

Lose one of these and something a person did, such as deleting a drop, never happens for their pals.

| Name | What it is | Format |
| --- | --- | --- |
| `poopalz.toDelete.<account id>` | Drops to delete | List of text, drop ids |
| `poopalz.toShow.<account id>` | Drops whose details changed for the inner bowl | List of text, drop ids |
| `poopalz.toMove.<account id>` | Log entries whose drops have an old time there | List of text, entry ids |
| `poopalz.findableToSend.<account id>` | What they chose for "Let pals find me", until our server has it. **Losing a no would leave somebody findable who asked not to be.** | Yes or no |
| `poopalz.tooOld.<account id>` | How many drops got too old to send, to tell them | Number |
| `poopalz.invited.<account id>` | Who each invite code was texted to | JSON as data, text dates: invite code to `Invitee` (`name`, `contact`, `email`, `nudgedAt`, `unsaid`) |
| `poopalz.invited` | The same, from builds up to 1.0 that kept one for the whole phone. It moves to the first account. | The same |
| `poopalz.unsentCounts` | Counts to send when somebody next opens the app, at most 100 | List of text |

### What they've chosen, seen and been told

| Name | What it is | Format |
| --- | --- | --- |
| `poopalz.name` | The name on this phone | Text |
| `poopalz.pals` | The pals last heard of, to show before the server answers | JSON as data, text dates: list of `Pal` |
| `poopalz.onboarded` | They've been through the welcome | Yes or no |
| `poopalz.pendingInvite` | An invite link they opened and haven't answered | Text, the code |
| `poopalz.inviteIsDead` | That invite doesn't work any more | Yes or no |
| `poopalz.linkSecret` | What makes a sign-in email or code work only on the phone that asked | Text |
| `poopalz.ownWords` | The last three things they wrote with a drop | List of text |
| `poopalz.lastLines` | The last of our lines sent for each kind, so it isn't the same twice | Kind to number |
| `poopalz.detailsSkipped.<account id>` | The entry they skipped details for | Text, an entry id |
| `poopalz.sawReactions` | The newest reaction they've seen | Date |
| `poopalz.sawStreaks` | Each pal's streak when they last looked | Pal id to number |
| `poopalz.rememberWhere` | Who turned on remembering where, and when | Account id to date |
| `poopalz.whereStopped` | Whose "where" stopped working, and when | Account id to date |
| `poopalz.whereStopSeen` | The stop they've been told about: the date in `poopalz.whereStopped` when they saw it | Account id to date |
| `poopalz.zones.<account id>` | The time zones the phone has been in, for the "pooping?" ask | JSON as data, number dates: list of `zone` and `since` |
| `poopalz.pushAsked`, `poopalz.pushAskedAtDrop` | We've asked about notifications | Yes or no |
| `poopalz.countingOff` | They turned our counts and crash reports off. **Losing it would count somebody who said no.** | Yes or no |
| `poopalz.lidOpened` | They've opened the lid on a Duo's cover | Yes or no |

### The "pooping?" ask

| Name | What it is | Format |
| --- | --- | --- |
| `poopalz.poopingOffer` | How far they are with adding the shortcut | Text: `new`, `pings`, `add`, `beenToShortcuts` or `worked` |
| `poopalz.poopingAsks.<account id>` | How often they want it, its last asks and what came of them. **Losing it would ask somebody who turned it off.** | JSON as data, number dates: `howOften` (`upToThree`, `onceADay` or `off`), `asks`, `opened`, `saidAway`, `saidWeekly`, `hasRun` (the shortcut has run here) |
| `poopalz.askedPooping` | When it last asked, until the one above is saved | Date |
| `poopalz.ranPooping` | When the shortcut last ran | JSON as data, number dates: `at`, `showed` |
| `poopalz.poopingMet` | They've seen the classic line | Yes or no |
| `poopalz.poopingDeck` | Which lines are left to deal | JSON as data: `left`, `last` |
| `poopalz.poopingRested` | When the line that rests for a month last showed | Date |
| `poopalz.poopingLast` | The last line shown and what came of it | JSON as data, number dates |

### Counting and the toilet's character

| Name | What it is | Format |
| --- | --- | --- |
| `poopalz.comingBack` | First day of each thing used, and what's still to be told | JSON as data, number dates: `ComingBack` |
| `poopalz.countedOn` | The day each once-a-day count last went, so it doesn't go twice | Count to day, such as `2026-12-31` |
| `poopalz.show` | What he remembers: lines said, and how far his story is | JSON as data: `Show.Memory` |
| `poopalz.showTold` | The newest news he has told | Date |
| `poopalz.showSpecial` | The last special line he said | Text |
| `AppProof.key`, `AppProof.newKey` | The name of this phone's App Attest key, kept by app-services. The key is in the phone and stays there. A new one is made if this is lost. | Whatever app-services saves |

## Kept by iOS for the app

| What | Its name | What the shared pages need |
| --- | --- | --- |
| Drops iOS sends by itself when there's signal | Background session `com.poopalz.app.drops`. Each task's description is the drop as JSON. | Open that session, or drops iOS has taken go without the app hearing. They're in the outbox too, and carry the same key, so nothing is lost or sent twice. **Signing out has to cancel them,** as today's app does, or they can still go as the person who left. |
| Notification permission and the push token | The app's bundle id, `com.poopalz.app` | The same bundle id |
| The "pooping?" notification | `pooping`, with the line in `userInfo["line"]`, except for ones that aren't counted, and which ask it was in `userInfo["asked"]`, in seconds since 1970 | A tap on one from before has to open the wheel |
| Notifications from pals that are still on the phone | Each carries `kind`, `dropId`, `liveDropId` and `invite`, as `PushRoute` reads them | A tap has to open the same place |
| Reacting from a notification | Category `drop`, with four buttons, each named by its emoji | The same category and names, or the buttons on one that's already there do nothing |
| The notice that a reaction from a notification didn't go | A notification named by the drop's id | A tap on one from before has to open the drop |
| The home-screen widget and the control | Kinds `drop` and `drop.control`, in `com.poopalz.app.widget`. They keep nothing. | The same kinds, or people's widgets go blank. The widget opens `poopalz://drop`, or `poopalz://drop/<kind>` from its buttons (`goodOl`, `perfect`, `coffee`, `gassy`). The shared page takes the kind as `/drop?kind=<kind>`. The control runs `OpenWheelIntent`. |
| Siri and Shortcuts | The intents in [`DropIntents.swift`](../Poopalz/App/DropIntents.swift) and `OpenWheelIntent` | The same names and settings, or people's own shortcuts stop working |

There's no app group: nothing is shared with the widget.
