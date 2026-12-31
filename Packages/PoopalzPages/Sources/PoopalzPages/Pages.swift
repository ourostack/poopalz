#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Every page, by the name a link opens it with: `/toilet` is The Toilet. In the order of their names, one to a line, so
/// two pages added at once don't meet here.
enum Pages {
    private static let all: [String: @Sendable (Date) -> any Page] = [
        "signin": { _ in SignIn() },
        "toilet": { Toilet.madeUp(now: $0) },
    ]

    /// The page of that name, or The Toilet, on made-up pals until pages read the real feed.
    static func open(_ name: String?, now: Date) -> any Page {
        (name.flatMap { all[$0] } ?? { Toilet.madeUp(now: $0) })(now)
    }

    static var names: [String] { all.keys.sorted() }
}
