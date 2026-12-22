# Poopalz

**Tell your pals you're pooping.** Pick your poo, tell your pals, collect high-fives. Underneath, a private gut log that only your phones can open.

Poopalz started in 2016 as an iPhone app Ari Mendelow designed and Joshua Meier coded (with graphics by Ari and Oren Mendelow). This is the modern rebuild: native SwiftUI on Ouro HX for Apple, with two sites:

- **poopalz.com**: the fun side. Get the TestFlight beta here.
- **poopalz.org**: the health side. General wellness only: we track and nudge, we never diagnose.

## Layout

| Path | What |
|---|---|
| `Poopalz/` | The iPhone app (SwiftUI, [Ouro HX](https://github.com/ourostack/ouro-ui-apple)) |
| `Packages/PoopalzCore/` | Pure logic: poo types, the private log, streaks, the gut report. `swift test` on a Mac. |
| `sites/` | poopalz.com and poopalz.org on Cloudflare Workers, plus the TestFlight invite API |
| `distribution/` | App Store Connect and TestFlight manifest ([apple-distribution-kit](https://github.com/ourostack/apple-distribution-kit)) |

## Build

```sh
brew install xcodegen
xcodegen generate
open Poopalz.xcodeproj
```
