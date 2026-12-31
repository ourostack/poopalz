#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Every page, by the name a link opens it with: `/toilet` is The Toilet. They're all here already, so whoever describes
/// one changes only its own file.
enum Pages {
    private static let all: [String: @Sendable (Date) -> any Page] = [
        "drawing": Drawing.init(now:),
        "drop": Wheel.init(now:),
        "export": Export.init(now:),
        "frame": Frame.init(now:),
        "hello": FirstRun.init(now:),
        "how": HowItWent.init(now:),
        "ideas": Ideas.init(now:),
        "log": LogBook.init(now:),
        "loo": Loo.init(now:),
        "me": Me.init(now:),
        "metoo": MeToo.init(now:),
        "pals": PalList.init(now:),
        "pooping": PoopingAsk.init(now:),
        "review": YourReview.init(now:),
        "settings": Settings.init(now:),
        "signin": { _ in SignIn() },
        "toilet": Toilet.madeUp(now:),
    ]
    /// What opens when nothing else is asked for.
    static let first = "toilet"

    static func open(_ name: String, now: Date) -> (any Page)? { all[name]?(now) }

    static var names: [String] { all.keys.sorted() }
}
