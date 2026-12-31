# The shared pages

Poopalz on iPhone, Android and the web, described once in Swift ([`Packages/PoopalzPages`](../Packages/PoopalzPages)) and drawn by each platform's own Ouro UI kit. Nobody gets these yet: people on iPhone have the app in [`Poopalz`](../Poopalz).

**What's left** is the [open issues labelled `page-needed`](https://github.com/ourostack/poopalz/issues?q=is%3Aopen+label%3Apage-needed). A workflow keeps them, from today's app and what's here ([how it knows](https://github.com/ourostack/ouro-ui/blob/main/scripts/page-needs.mjs)). [`pages.json`](pages.json) says which of the app's views are one page, and why some aren't pages.

## Add a page

Several people do this at once, so each page has files of its own.

1. **List what today's page does,** from its SwiftUI on `main` that day: every button, message, rule and state, each marked keep, change or drop. It goes in the pull request.
2. **Describe it** in `Packages/PoopalzPages/Sources/PoopalzPages/<Page>.swift`, as a type that is a [`Page`](../Packages/PoopalzPages/Sources/PoopalzPages/Page.swift). [`Toilet.swift`](../Packages/PoopalzPages/Sources/PoopalzPages/Toilet.swift) is a short one, and [`SignIn.swift`](../Packages/PoopalzPages/Sources/PoopalzPages/SignIn.swift) one that types and asks the server.
   - Put `/// Draws: SettingsView, SourcesSheet` above the type, with the names of the views it takes the place of.
   - Rules `PoopalzCore` has already stay there. Move one into `PoopalzRules` when the page needs it, and don't write it again.
   - Use made-up people and words, the same every time.
   - A part is one of core's [composed parts](https://github.com/ourostack/ouro-ui-core/blob/main/src/composed.mts) or [screen parts](https://github.com/ourostack/ouro-ui-core/blob/main/src/screen.mts).
3. **Name it** in [`Pages.swift`](../Packages/PoopalzPages/Sources/PoopalzPages/Pages.swift), one line. Its name opens it on every platform: `poopalz-pages://open/settings` on a phone, `/settings` in a browser.
4. **Test its rules** in `Tests/PoopalzPagesTests/<Page>Tests.swift`. They run on Linux: `swift test --package-path Packages/PoopalzPages`.
5. **Press it** on each platform, in light and dark. Call the pictures `<page>-light` and `<page>-dark`, as in `settings-light`.
   - **iPhone:** `pages/iphone/Tests/<Page>Tests.swift`
   - **Android:** `pages/android/press/src/main/java/com/poopalz/pages/test/<Page>Test.java`
   - **Web:** beside The Toilet's, in the browser app's `press` script
6. **Look at the pictures** beside today's page. They're in the run's artifacts `iphone`, `android` and `web`. Put them in the pull request.

**When a part is missing:** a kit that doesn't draw one of core's parts yet has an issue for it, so land the page with its tests on the platforms that can draw it, and leave the page's issue open for the rest. A part core doesn't have gets one issue in [ouro-ui-core](https://github.com/ourostack/ouro-ui-core/issues), written for any app. Look for it first, because another page may need it too. Don't draw it here by hand.
