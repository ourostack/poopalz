#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Settings: what you can change, and where our facts come from. Nobody has described it yet.
struct Settings: Page {
    init(now: Date) {}

    mutating func hear(_ event: Event, now: Date) -> Job? { nil }

    func page(now: Date) -> Node { unmade("Settings", "settings") }
}
