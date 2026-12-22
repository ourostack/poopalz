import Foundation
import PoopalzCore

/// How this launch is set up. Launch arguments land in `UserDefaults`' argument domain, so
/// `-PoopalzAPIBase https://...` overrides the API and `-PoopalzFakeAPI YES` swaps in the in-memory fake.
struct AppConfig {
    /// The one place the API's address lives.
    static let defaultAPIBase = HTTPPoopalzService.defaultBase

    var apiBase: URL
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
    /// Start signed in as "Ari" (fake only).
    var skipOnboarding: Bool
    /// Wipe everything at launch.
    var reset: Bool
    /// The tab to open on.
    var tab: String?
    /// Run the fake as if the network were down.
    var offline: Bool

    static func current(_ defaults: UserDefaults = .standard) -> AppConfig {
        let base = defaults.string(forKey: "PoopalzAPIBase").flatMap(URL.init(string:)) ?? defaultAPIBase
        return AppConfig(
            apiBase: base,
            fakeAPI: defaults.bool(forKey: "PoopalzFakeAPI"),
            seedPals: defaults.bool(forKey: "PoopalzSeedPals"),
            invited: defaults.bool(forKey: "PoopalzInvited"),
            seedInvites: defaults.bool(forKey: "PoopalzSeedInvites"),
            seedLog: defaults.bool(forKey: "PoopalzSeedLog"),
            lostKey: defaults.bool(forKey: "PoopalzLostKey"),
            skipOnboarding: defaults.bool(forKey: "PoopalzSkipOnboarding"),
            reset: defaults.bool(forKey: "PoopalzReset"),
            tab: defaults.string(forKey: "PoopalzTab"),
            offline: defaults.bool(forKey: "PoopalzOffline")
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
