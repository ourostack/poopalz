#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Every page, by the name a link opens it with: `/settings` is Settings. They're all here already, so whoever describes
/// one changes only its own file.
enum Pages {
    private static let all: [String: @Sendable (Value, Date) -> any Page] = [
        "addpal": AddPal.init(given:now:),
        "drawing": Drawing.init(given:now:),
        "drop": Wheel.init(given:now:),
        "editprofile": EditProfile.init(given:now:),
        "export": Export.init(given:now:),
        "frame": Frame.init(given:now:),
        "hello": FirstRun.init(given:now:),
        "how": HowItWent.init(given:now:),
        "ideas": Ideas.init(given:now:),
        "log": LogBook.init(given:now:),
        "loo": Loo.init(given:now:),
        "me": Me.init(given:now:),
        "metoo": MeToo.init(given:now:),
        "newlink": NewLink.init(given:now:),
        "palmore": PalMore.init(given:now:),
        "pals": PalList.init(given:now:),
        "pooping": PoopingAsk.init(given:now:),
        "review": YourReview.init(given:now:),
        "settings": Settings.init(given:now:),
        "signin": { _, _ in SignIn() },
        "toilet": { Toilet.madeUp(now: $1) },
    ]
    /// What opens when nothing else is asked for.
    static let first = "frame"

    /// The page of that name, given what it needs to know. Without that, it shows something made up.
    static func open(_ name: String, given: Value = .nothing, now: Date) -> (any Page)? { all[name]?(given, now) }

    static var names: [String] { all.keys.sorted() }
}
