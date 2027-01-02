import Foundation
import OuroApp

/// What a page asks this iPhone for. Each file in `jobs/` is one, named after it: `App.Pooping` is the type `Pooping` in
/// `Pooping.swift`.
@MainActor protocol PageJob: SendableMetatype {
    /// After this long it's answered `timed-out`.
    static var limit: Duration { get }
    static func answer(_ input: OuroAppValue) async throws -> OuroAppValue
    /// The app has started. `open` shows the page of a link.
    static func started(open: @escaping @MainActor (URL) -> Void)
}

extension PageJob {
    static var limit: Duration { .seconds(30) }
    static func started(open: @escaping @MainActor (URL) -> Void) {}
}
