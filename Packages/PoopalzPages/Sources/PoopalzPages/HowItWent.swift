#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// How'd it go?: what one was like, for your log only. Nobody has described it yet.
struct HowItWent: Page {
    init(given: Value, now: Date) {}

    mutating func hear(_ event: Event, now: Date) -> Job? { nil }

    func page(now: Date) -> Node { unmade("How'd it go?", "how") }
}
