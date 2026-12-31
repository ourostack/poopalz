# Moving your log to a new phone

The design for [#615](https://github.com/ourostack/poopalz/issues/615). Nothing here is built, and nobody but its author has tried to break it yet. That comes before any building.

Your log is locked with a key we never have ([LOG-FORMAT.md](LOG-FORMAT.md)). This is how that key gets from the phone that has it to one that doesn't, with one tap.

## What people see

1. **New phone,** after signing in: "Your log's still locked. Open Poopalz on your old phone." The old phone gets a push too.
2. **Old phone:** "New phone, is this you? Tap the picture it's showing." Under it are twelve cards and a "Not me" button. Each card is three emoji. It also says "Not holding a new phone? Tap Not me. We'll never message or call you about this."
3. **New phone:** the same three emoji, large, with "Tap this on your old phone".
4. One tap on the matching card. The new phone says "Your log's here: 214 poos, the last one yesterday at 8:40pm. Private pictures stay on your old phone." Until then both say to keep the old phone.

Nothing starts from Settings, nothing is scanned or typed, and no key is ever on a screen.

- **"Not me", or a wrong card:** the old phone says "Nothing was moved." The new one says "That didn't match. Your log is still on your old phone." and has "Try again".
- **No answer:** nothing changes on either. The new phone keeps logging by itself, never replaces the backup, and asks again the next time it's opened.
- **The old phone is gone:** "Start over" stays, with its own yes, as today.

## Why "Yes, it's me" isn't enough

Two devices that share no secret meet only through our server. A dishonest server can give the old phone its own key and say it's the new phone's. Both screens then look exactly as they should, so the yes a person gives is the same yes either way, and the old phone hands our server the log's key. No cryptography between the two devices changes that. Something has to travel between them that our server can't alter, and here that's the person's eyes.

The four we looked at all carry something that way, or lean on a secret the devices already share:

| | What the person does | What it carries |
|---|---|---|
| [Signal](https://github.com/signalapp/Signal-Android/blob/main/app/src/test/java/org/thoughtcrime/securesms/linkdevice/LinkDeviceUriParsingTest.kt) | Scans a code | The new device's public key |
| [WhatsApp](https://www.whatsapp.com/security/WhatsApp-Security-Whitepaper.pdf) | Scans a code, or types eight characters | The new device's key and a secret, or a secret the key exchange is locked with |
| [iCloud Keychain](https://support.apple.com/guide/security/secure-keychain-syncing-sec0a319b35f/web) | Approves on a device they have | A device already in the circle vouches for the new one, with a signature that also needs a key made from the account's password |
| [Matrix](https://spec.matrix.org/v1.13/client-server-api/#short-authentication-string-sas-verification) | Compares seven emoji and says they match | 42 bits made from both devices' keys |

Matrix is the nearest. We take its emoji and its order of messages, which is [ZRTP's](https://www.rfc-editor.org/rfc/rfc6189#section-4.4.1.1): one side is bound to its key before it sees the other's, so somebody in between gets one guess. Two things differ. Picking a card replaces "They match", because people say yes to that without looking. And the card that's picked is a secret of the new device, so the one tap also tells the new device that a person holding the old phone answered.

## The messages

N is the new device and O the old one. The server passes these along and checks none of them. `H` is SHA-256, and every value that goes into a hash has its length in front. All of them include `poopalz.move.v1`, the account id and the id N made for this try.

| | From | Holds |
|---|---|---|
| 1 | N | `C1 = H("key", N's public key, r1)` and `C2 = H("card", c, r2)`, where `c` is a random number from 0 to 11, and `r1` and `r2` are 32 random bytes each |
| 2 | O, once somebody opens the app | O's public key, made for this try |
| 3 | N | N's public key and `r1`. O checks them against `C1` |
| | | Both work out the shared secret and the twelve cards. N shows card `c`. O shows all twelve in an order of its own |
| 4 | O, after a tap on card `j` | `D = H("pick", j, r3)`, with `r3` 32 random bytes |
| 5 | N | `c` and `r2`. O checks them against `C2`, and that `c` is `j` |
| 6 | O | `j`, `r3`, and the box: the log's key and the SHA-256 of the backup O has just saved, sealed. N checks `D`, and that `j` is `c`, before it opens the box |
| 7 | N, once the log has opened | A code only the other end of this exchange can make. O then says the log is across |

- **Keys:** ECDH on P-256, new for every try and kept in memory only. iPhone, Android and browsers all have it built in, so we write no curve arithmetic. HKDF-SHA256 makes a separate key for the cards, the box and message 7, with the hash of messages 1 to 3 as its salt. The box is AES-256-GCM, and messages 1 to 5 are its additional data.
- **Cards:** card `i` is three emoji from Matrix's list of 64, so 18 bits, from HMAC-SHA256 of `i` with the cards' key. If two of the twelve are the same, both devices work out the set again with a counter.
- **Pictures have names,** for VoiceOver and TalkBack, and for emoji that look different on the two devices.
- **N keeps nothing** until the log's key matches the backup's `keyId`, the backup's SHA-256 is the one in the box, and it opens. If another phone saved in between, it's a new try. A version number wouldn't do, because the server hands those out.

## Tries

- A try ends ten minutes after message 2, and when either app closes. A picture never changes by itself: a new one needs a tap on "Try again" or the app being opened.
- Each device joins one try each time that happens, and no second one if the first goes quiet. The server can work out the old phone's cards before it sends message 3, so with free restarts it could keep going until they suited it.
- **On the old phone,** a wrong card and "Not me" each count. After three in seven days it asks nothing more until those seven days are over. The count is saved before message 4 goes out.
- **On the new phone,** every try that sent message 5 and didn't end in a log counts, whatever the server says went wrong. After three in seven days it stops too, and says the log is still on the old phone.
- One old phone answers a try. When somebody has two, the first one opened takes it.

## What a dishonest server could still do

"The server" is everything we run, and anybody who has taken it over.

| It could | What happens |
|---|---|
| Swap the keys, with somebody who looks | None of the cards match, apart from about 1 chance in 262,144 for the card it needs. They tap "Not me" and nothing moves |
| Swap the keys, or make up a new phone, with somebody who taps without looking | It has 1 chance in 12 for each tap, and at most three taps in seven days, so about 1 in 4 over those. Each old phone has a count of its own. A plain yes would give it the log every time |
| Answer the new phone itself, with a key and a log it made up | It has the same 1 chance in 12, because it has to commit to a card before the new phone says which was right. If it gets through, the new phone shows a log that isn't theirs, and what they add on that phone could be read. The old log stays locked. That's why the new phone says how many poos arrived and when the last one was |
| Say the backup is older than it is | It isn't the one the box names, so it's refused |
| Lose messages, hide the backup or delete it | It can do this today. The log on the old phone is untouched |
| Know that a move happened, when, and between which kinds of device | It sees that, and keeps it for a day at most |
| **Serve a browser different code** | **Nothing here stops it.** See below |

It also can't help with somebody who has your sign-in, rings you up and talks you into tapping the picture on their screen. The words on the old phone are the defence.

## The browser

A phone's app comes from Apple or Google, the same for everybody, and stays as it is until an update. A browser gets our page from our server each time. A dishonest server could send one person a page that opens their log and then posts it, a week after a perfect move. A code to scan wouldn't change that, and neither would any other way to link: the browser has to be able to open the log, and the server decides what the browser runs.

So for a browser, one tap can't be made safe against our own server. The closest safe design is this same exchange, in a page whose code something else vouches for. No browser does that for ordinary sites yet: [WAICT](https://hacks.mozilla.org/2026/05/trustworthy-javascript-for-the-open-web/) is a prototype, and WhatsApp asks people to install [an extension](https://engineering.fb.com/2022/03/10/security/code-verify/) for it.

Phones go first. The exchange is built so a browser can take part, and it's tested there on made-up people, but no old phone hands a real log to a browser until Ari has decided whether a browser may hold one on those terms.

The old phone can't check for itself what the other end is, because the server could lie about that too. The person can: they're holding it.

## How it's tested

Shared examples in `test/`, as the log has, so every app makes the same cards from the same keys. Then the real code for both ends, with a server in between that:

1. passes everything along: the log opens, and both ends say so
2. swaps the keys, with a person who looks: no card is theirs, and nothing moves
3. swaps the keys, with a person who taps anything: over many tries it gets through 1 time in 12 and no more
4. answers the new phone by itself: the same
5. sends messages late, twice, out of order, or from another try or account: refused
6. drops each message in turn, and starts again at once: nothing changes on either, the tries are counted, and neither joins a second one by itself
7. passes on an older backup under a newer version number: refused

And "Not me", and no answer at all: the log, the key and the backup are byte for byte what they were on both.
