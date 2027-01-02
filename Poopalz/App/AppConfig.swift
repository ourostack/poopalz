import Foundation
import PoopalzCore

/// How this launch is set up. Launch arguments land in `UserDefaults`' argument domain, so
/// `-PoopalzAPIBase https://...` overrides the API and `-PoopalzFakeAPI YES` swaps in the in-memory fake.
struct AppConfig {
    /// The one place the API's address lives.
    static let defaultAPIBase = HTTPPoopalzService.defaultBase

    /// Where the app goes when nobody names an API. On a phone that's the real one. A simulator goes nowhere: a push, a
    /// link or the home icon opens the app without a test's launch arguments, and its taps were counted as people's (#315).
    /// To use the real API on a simulator, launch with `-PoopalzAPIBase https://api.poopalz.com`.
    static var unnamedAPIBase: URL {
        #if targetEnvironment(simulator)
        URL(string: "http://127.0.0.1:9")!
        #else
        defaultAPIBase
        #endif
    }

    static let defaultIdeasBase = URL(string: "https://ideas.ouro.bot")!

    static var unnamedIdeasBase: URL {
        #if targetEnvironment(simulator)
        URL(string: "http://127.0.0.1:9")!
        #else
        defaultIdeasBase
        #endif
    }

    var apiBase: URL
    /// Where the idea board is, and which one. A simulator goes nowhere, as with the API. Named with `-PoopalzIdeasBoard`, it's
    /// the real service even in a fake run, and `rehearsal` is the board for made-up ideas.
    var ideasBase = AppConfig.unnamedIdeasBase
    var ideasBoard: String?
    /// Use ``FakePoopalzService`` (UI tests, screenshots, previews).
    var fakeAPI: Bool
    /// Seed the fake with pals and a feed.
    var seedPals: Bool
    /// Someone has already invited the email you sign up with (fake only).
    var invited: Bool
    /// Invites are out, one in each state (fake only). Without `skipOnboarding`, first run opens on bringing a pal.
    var seedInvites: Bool
    /// Seed the private log with a few weeks of drops (screenshots).
    var seedLog: Bool
    /// There's a backed-up log this phone has no key for (fake only).
    var lostKey: Bool
    /// Start signed in as "Robin", who is made up (fake only).
    var skipOnboarding: Bool
    /// Wipe everything at launch.
    var reset: Bool
    /// The tab to open on.
    var tab: String?
    /// Run the fake as if the network were down.
    var offline: Bool
    /// The fake's reads don't answer until ``letAnswersGo`` is posted, so a test can see what the app says before it has heard.
    var holdAnswers = false
    static let letAnswersGo = "com.poopalz.letAnswersGo"
    /// Posted once an answer is waiting.
    static let answersHeld = "com.poopalz.answersHeld"
    /// Posted back once answers that were waiting have gone.
    static let answersWent = "com.poopalz.answersWent"

    static func current(_ defaults: UserDefaults = .standard) -> AppConfig {
        let base = defaults.string(forKey: "PoopalzAPIBase").flatMap(URL.init(string:)) ?? unnamedAPIBase
        return AppConfig(
            apiBase: base,
            ideasBase: defaults.string(forKey: "PoopalzIdeasBoard") == nil ? unnamedIdeasBase : defaultIdeasBase,
            ideasBoard: defaults.string(forKey: "PoopalzIdeasBoard"),
            fakeAPI: defaults.bool(forKey: "PoopalzFakeAPI"),
            seedPals: defaults.bool(forKey: "PoopalzSeedPals"),
            invited: defaults.bool(forKey: "PoopalzInvited"),
            seedInvites: defaults.bool(forKey: "PoopalzSeedInvites"),
            seedLog: defaults.bool(forKey: "PoopalzSeedLog"),
            lostKey: defaults.bool(forKey: "PoopalzLostKey"),
            skipOnboarding: defaults.bool(forKey: "PoopalzSkipOnboarding"),
            reset: defaults.bool(forKey: "PoopalzReset"),
            tab: defaults.string(forKey: "PoopalzTab"),
            offline: defaults.bool(forKey: "PoopalzOffline"),
            holdAnswers: defaults.bool(forKey: "PoopalzHoldAnswers")
        )
    }

    /// The APNs environment to register with: sandbox for Debug builds, production otherwise (TestFlight included).
    static var apnsEnvironment: String {
        #if DEBUG
        "sandbox"
        #else
        "production"
        #endif
    }
}
