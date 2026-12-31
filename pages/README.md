# The shared pages

Poopalz on iPhone, Android and the web, described once in Swift ([`Packages/PoopalzPages`](../Packages/PoopalzPages)) and drawn by each platform's own Ouro UI kit. Nobody gets these yet: people on iPhone have the app in [`Poopalz`](../Poopalz).

**What's left** is the [open issues labelled `page-needed`](https://github.com/ourostack/poopalz/issues?q=is%3Aopen+label%3Apage-needed). A workflow keeps them, from today's app and what's here ([how it knows](https://github.com/ourostack/ouro-ui/blob/main/scripts/page-needs.mjs)). [`pages.json`](pages.json) says which of the app's views are one page, and why some aren't pages.

## Add a page

Many people do this at once, so each page has files of its own, and every page has its file and its name already.

1. **Claim its issue** with `gh ouro-pr claim <number>` ([how](https://github.com/ourostack/.github/blob/main/agents/claim-before-building.md)).
2. **List what today's page does,** from its SwiftUI on `main` that day: every button, message, rule and state, each marked keep, change or drop. It goes in the pull request.
3. **Describe it** in its file in `Packages/PoopalzPages/Sources/PoopalzPages`, which the issue names. It's a [`Page`](../Packages/PoopalzPages/Sources/PoopalzPages/Page.swift). [`Toilet.swift`](../Packages/PoopalzPages/Sources/PoopalzPages/Toilet.swift) is a short one, and [`SignIn.swift`](../Packages/PoopalzPages/Sources/PoopalzPages/SignIn.swift) one that types and asks the server.
   - To send somebody to another page, or open one over this one, use `takeGo()` with its name from [`Pages.swift`](../Packages/PoopalzPages/Sources/PoopalzPages/Pages.swift). A sheet is a page whose root is a `Screen.Sheet`. It can be opened before anybody has described it.
   - Rules `PoopalzCore` has already stay there. Move one into `PoopalzRules` when the page needs it, and don't write it again.
   - Use made-up people and words, the same every time.
   - A part is one of core's [composed parts](https://github.com/ourostack/ouro-ui-core/blob/main/src/composed.mts) or [screen parts](https://github.com/ourostack/ouro-ui-core/blob/main/src/screen.mts).
4. **Test its rules** in `Tests/PoopalzPagesTests/<Type>Tests.swift`. They run on Linux: `swift test --package-path Packages/PoopalzPages`.
5. **Press it** on each platform, in light and dark, and keep a picture of each: `<type>-light` and `<type>-dark`, in lower case, as in `settings-light`. A link opens it, such as `poopalz-pages://open/settings` on a phone.
   - **iPhone:** `pages/iphone/Tests/<Type>Tests.swift`
   - **Android:** `pages/android/press/src/main/java/com/poopalz/pages/test/<Type>Test.java`
   - **Web:** `press.mjs`, in the browser app's folder. ourostack/poopalz#512 is giving the browser links and answers from the server, so a page that needs either goes there once that's in.
6. **Look at the pictures** beside today's page. They're in the run's artifacts `iphone`, `android` and `web`. Put them in the pull request.
7. **When everything marked keep is there,** put `/// Draws: SettingsView, SourcesSheet` above its type, with the views the issue names. The issue closes by itself. Until then, write "Part of" the issue in a pull request.

**When a part is missing:** a kit that doesn't draw one of core's parts yet has an issue for it, so land what the others can draw. A part core doesn't have gets one issue in [ouro-ui-core](https://github.com/ourostack/ouro-ui-core/issues), written for any app. Look for it first, because another page may need it too. Don't draw it here by hand.
