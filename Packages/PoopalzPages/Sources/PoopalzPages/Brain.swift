#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Hears what happens from the platform's Ouro UI host and answers with the page, both as JSON.
/// The messages are in ouro-ui-core's docs/decisions/2026-12-29-app-host.md.
public struct Brain {
    private struct Message: Decodable {
        var type: String
        /// Milliseconds since 1970.
        var now: Double
        var id: String?
        var event: String?
    }

    private struct Reply: Encodable {
        var v = 2
        var tree: Node
        var wakeAt: Int64?
    }

    private var toilet: Toilet?

    public init() {}

    public mutating func reply(to message: Data) throws -> Data {
        let message = try JSONDecoder().decode(Message.self, from: message)
        let now = Date(timeIntervalSince1970: message.now / 1000)
        var toilet = message.type == "start" ? .madeUp(now: now) : self.toilet ?? .madeUp(now: now)
        if message.type == "event", message.event == "press", let id = message.id { toilet.press(id, now: now) }
        self.toilet = toilet
        return try JSONEncoder().encode(Reply(
            tree: toilet.page(now: now),
            wakeAt: toilet.nextChange(after: now).map { Int64(($0.timeIntervalSince1970 * 1000).rounded()) }
        ))
    }
}

extension Toilet {
    /// Made-up pals, until pages read the real feed.
    static func madeUp(now: Date) -> Toilet {
        // The host sends the time zone's name, and Swift has no zone tables here, so days turn over in UTC for now.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let felix = PersonRef(id: "felix", name: "Felix"), maya = PersonRef(id: "maya", name: "Maya")
        return Toilet(items: [
            FeedItem(id: "d1", from: felix, type: .stanky, at: now.addingTimeInterval(-6 * 60), mine: false,
                     reactions: [Reaction(from: maya, emoji: "🙌", at: now.addingTimeInterval(-5 * 60))]),
        ], me: PersonRef(id: "me", name: "You"), calendar: calendar)
    }
}
