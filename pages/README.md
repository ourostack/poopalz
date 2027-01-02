# The shared pages

Poopalz on iPhone, Android and the web, described once in Swift ([`Packages/PoopalzPages`](../Packages/PoopalzPages)) and drawn by each platform's own Ouro UI kit. Nobody gets these yet: people on iPhone have the app in [`Poopalz`](../Poopalz). [`Packages/PoopalzLog`](../Packages/PoopalzLog) locks and opens the private log and what pals show each other, the way the iPhone app does ([format](../api/LOG-FORMAT.md)). Its tests open every backup in [`saved`](saved) on Linux, in WebAssembly, on Android and on a Mac, where today's app code also opens what it locked. No page uses it yet.

**What's left** is the [open issues labelled `page-needed`](https://github.com/ourostack/poopalz/issues?q=is%3Aopen+label%3Apage-needed). A workflow keeps them, from today's app and what's here ([how it knows](https://github.com/ourostack/ouro-ui/blob/main/scripts/page-needs.mjs)). [`pages.json`](pages.json) says which of the app's views are one page, and why some aren't pages.

**What the switch must not lose** is in [on-the-phone.md](on-the-phone.md): every file, key and setting today's iPhone app keeps, and which of them the shared pages can open.

## Add a page

Many people do this at once, so each page has files of its own, and never edits a list. A page's file is enough for a link to open it: the lists are made from the files that are there, each time they're built.

1. **Claim its issue,** unless whoever started you has, with `gh ouro-pr claim <number>` ([how](https://github.com/ourostack/.github/blob/main/agents/claim-before-building.md)).
2. **List what today's page does,** from its SwiftUI on `main` that day: every button, message, rule and state, each marked keep, change or drop. It goes in the pull request, or in your last message if you can't write there.
3. **Describe it** in its file in `Packages/PoopalzPages/Sources/PoopalzPages`, which the issue names. It's a [`Page`](../Packages/PoopalzPages/Sources/PoopalzPages/Page.swift). [`Toilet.swift`](../Packages/PoopalzPages/Sources/PoopalzPages/Toilet.swift) is a short one, and [`SignIn.swift`](../Packages/PoopalzPages/Sources/PoopalzPages/SignIn.swift) one that types and asks the server.
   - To send somebody to another page, open one over this one or go back, use `takeGo()` with its name: its type's in lower case, such as `addpal` for `AddPal`, unless [`Pages.swift`](../Packages/PoopalzPages/Sources/PoopalzPages/Pages.swift) or its own file gives it a `link`. It can be opened before anybody has described it. Drop, Feed, Pals and Me show in the frame, whether a page or a link names them. Say which entry or pal with `given`, which its `init` gets. What it brings back comes to this page as an event called `returned`. That comes even when it brings nothing, so ask the phone again there for what may have changed. When there's no way back, such as after signing out, `.start` opens a page with nothing under it. A sheet is a page whose root is a `Screen.Sheet`.
   - To say something a screen reader wouldn't hear of otherwise, use `takeSay()`. To do something by itself later, such as close, give the time in `nextChange` and do it in `passed`.
   - To load something as your page opens, or look again when somebody comes back to the app, answer the event called `shown`. `poopalz-pages://open/settings?tab=pings` brings it `event.value["tab"]`.
   - What a part says is in the event's `value`, such as `event.value["tab"]?.text`. To save, load or ask the phone for anything, return a `Job` with `.ask` and a kind from [core's list](https://github.com/ourostack/ouro-ui-core/blob/main/docs/decisions/2026-12-29-app-host.md).
   - Your page needs only its own files for all of this. If it does need a change to `Brain.swift`, `Page.swift` or `Job.swift`, make that a small pull request of its own first, because other pages use them too.
   - Rules `PoopalzCore` has already stay there. Move one into `PoopalzRules` when the page needs it, and don't write it again.
   - Use made-up people and words, the same every time. For who is signed in and who their pals are, use [`YouAndPals`](../Packages/PoopalzPages/Sources/PoopalzPages/YouAndPals.swift), as [`Wheel.swift`](../Packages/PoopalzPages/Sources/PoopalzPages/Wheel.swift) does, and keep the made-up ones for when nobody is.
   - A part is one of core's [composed parts](https://github.com/ourostack/ouro-ui-core/blob/main/src/composed.mts) or [screen parts](https://github.com/ourostack/ouro-ui-core/blob/main/src/screen.mts).
4. **Test its rules** in `Tests/PoopalzPagesTests/<Type>Tests.swift`. They run on Linux: `swift test --package-path Packages/PoopalzPages`.
5. **Press it** on each platform, in light and dark, and keep a picture of each: `<type>-light` and `<type>-dark`, in lower case, as in `settings-light`. A link opens it, such as `poopalz-pages://open/settings` on a phone.
   - **iPhone:** `pages/iphone/Tests/<Type>Tests.swift`. `app.open` starts the app again with a link; `XCUIDevice.shared.system.open` hands it to the one that's running. After two quick starts, a third can show "The page can't show: bad-starts", so leave out `app.launch()` when you start with a link. Each test gets a new install, so only the starts within one test count.
   - **Android:** `pages/android/press/src/main/java/com/poopalz/pages/test/<Type>Test.java`. Press with `Press.on`, which looks again when the page was just redrawn and lifts a button out from under the phone's own Back and Home. Open it with `App.start` and end with `App.clear`, never `am start` or `pm clear` yourself: those can stop the whole check. When a test fails, the artifact's `failed-<Type>Test.png` is the screen at that moment, and the `.xml` beside it says what Android knew about each part.
   - **Web:** `sites/app/press/<type>.mjs`, in lower case, as [`toilet.mjs`](../sites/app/press/toilet.mjs) is
6. **Look at the pictures** beside today's page. The pull request's own run of "Pages drawn natively" presses all three on GitHub's machines, so you need no Mac or phone. It can't merge before the web and Android have passed; iPhone waits longer for a Mac, so look at it too. The run keeps the pictures as its artifacts `iphone`, `android` and `web`. Today's pages are in the artifacts of the newest [Pages run](https://github.com/ourostack/poopalz/actions/workflows/pages.yml). Link both in the pull request, or put the pictures in it. Once it's on `main`, [all four are side by side on one page](https://github.com/ourostack/poopalz/blob/pages-side-by-side/README.md). If today's page has no picture there, take one in [`SitePicturesUITests.swift`](../PoopalzUITests/SitePicturesUITests.swift), named after the page's file: `settings` for `Settings.swift`.
7. **When everything marked keep is there,** put `/// Draws: SettingsView, SourcesSheet` above its type, with the views the issue names. The issue closes by itself. Until then, write "Part of" the issue in a pull request.

**When a part is missing:** a kit that doesn't draw one of core's parts yet has an issue for it, so land what the others can draw. A part core doesn't have gets one issue in [ouro-ui-core](https://github.com/ourostack/ouro-ui-core/issues), written for any app. Look for it first, because another page may need it too. A part that is only Poopalz's, such as the wheel, is described once in [`parts`](parts) and drawn by this app on each platform, in files of its own ([below](#what-only-poopalz-has)).

## What only Poopalz has

A page brings files of its own for these too, so two pages can merge in either order. [`lists.mjs`](lists.mjs) makes each platform's lists from them. The names below are for a part called `App.ReviewCards` and a job called `App.Pings`.

| | Described in | iPhone, in `pages/iphone/Sources` | Android, in `pages/android/app/src/main/kotlin/com/poopalz/pages` | Web, in `sites/app/src` |
|---|---|---|---|---|
| **A part** a page shows | `pages/parts/App.ReviewCards.json` ([how](https://github.com/ourostack/ouro-ui-core/blob/main/docs/guides/a2ui.md)) | `ReviewCardsPart.swift`, with `ReviewCardsPart(part:)` | `ReviewCardsPart.kt`, with `OuroScreenPart.ReviewCardsPart()` | `review-cards.tsx`, with `ReviewCards` |
| **A job** a page asks the phone or browser for | the top of the page's Swift file | `jobs/Pings.swift`, with an `enum Pings: PageJob` | `jobs/Pings.kt`, with an `object Pings : PageJob`, still in `com.poopalz.pages` | `jobs/pings.ts`, with `export const pingsJob: PageJob` |

- **A part needs a drawing on all three,** or that platform doesn't build. A job can be on only some: the others answer `unsupported`.
- **A permission on Android** goes in a manifest of the page's own, `pages/android/app/src/main/manifests/<page>.xml`. To let another app open a file, keep it in a folder of its own inside the cache's `shared` folder, which `manifests/sharing.xml` lets them open already.
- **A part that Swift draws at every frame** has a way in of its own: a file each in `PagesDoor` and `PagesDoorJava`, as [`ThrowingDoor.swift`](../Packages/PoopalzPages/Sources/PagesDoor/ThrowingDoor.swift) and [`throwing.c`](../Packages/PoopalzPages/Sources/PagesDoorJava/throwing.c) are. The web asks it through `DrawContext`.

## Nobody loses anything

People on iPhone get these pages as an update to the app they have, so the pages must open everything it kept. [`on-the-phone.md`](on-the-phone.md) lists it. [`saved`](saved) has sets of it, one folder for each kind of phone, which a released build's own code saved for made-up people. `PoopalzTests/SavedSetsTests.swift` opens each and looks for everything in its `there.json`. `SavedSetsBothWaysTests.swift` opens each file, setting and key with the store the pages will save through, saves it again and lets today's app open it. A page that writes one of these adds a test that today's app opens what it wrote.

When a release keeps something new, add it to [`MakeSavedSets.swift`](../scripts/saved-sets/MakeSavedSets.swift), run the [Saved sets workflow](https://github.com/ourostack/poopalz/actions/workflows/saved-sets.yml), and commit what it uploads as a new `pages/saved/<build>`. Keep the older ones, because people update from those too.
