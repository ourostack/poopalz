#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Every page, by the name a link opens it with: `/settings` is Settings. The list is made from the files here each time
/// they're built (Plugins/ListPages), so a new page is in it without anybody writing it down.
enum Pages {
    /// What opens when nothing else is asked for.
    static let first = "frame"

    /// The page of that name, given what it needs to know. Without that, it shows something made up.
    static func open(_ name: String, given: Value = .nothing, now: Date) -> (any Page)? { all[name]?(given, now) }

    static var names: [String] { all.keys.sorted() }
}

extension Page {
    /// What a link calls it: its type's name in lower case. A page that wants another says so in its own file, as below.
    static var link: String { String(describing: Self.self).lowercased() }
}

extension FirstRun { static var link: String { "hello" } }
extension HowItWent { static var link: String { "how" } }
extension LogBook { static var link: String { "log" } }
extension PalList { static var link: String { "pals" } }
extension PoopingAsk { static var link: String { "pooping" } }
extension Wheel { static var link: String { "drop" } }
extension YourReview { static var link: String { "review" } }

extension SignIn { init(given: Value, now: Date) { self = .alone() } }
extension Toilet { init(given: Value, now: Date) { self = .madeUp(now: now) } }
