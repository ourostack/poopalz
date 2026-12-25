import Foundation

/// Silly things to have done, each earned once. Never for how often you go.
public enum Badge: String, CaseIterable, Sendable, Identifiable {
    case elbowThigh, hatTrick, calledIt, overflow, regulars, fullMenu, poet, poocasso

    public var id: String { rawValue }

    public var emoji: String {
        switch self {
        case .elbowThigh: "🤝"
        case .hatTrick: "🎩"
        case .calledIt: "🔮"
        case .overflow: "🚽"
        case .regulars: "🔥"
        case .fullMenu: "🍽️"
        case .poet: "🪶"
        case .poocasso: "🎨"
        }
    }

    public var name: String {
        switch self {
        case .elbowThigh: "Elbow Thigh Club"
        case .hatTrick: "Hat Trick"
        case .calledIt: "Called It"
        case .overflow: "Overflow"
        case .regulars: "Regulars"
        case .fullMenu: "Full Menu"
        case .poet: "Poo-et"
        case .poocasso: "Poocasso"
        }
    }

    public var how: String {
        switch self {
        case .elbowThigh: "Go at the same time as a pal."
        case .hatTrick: "Go three at once."
        case .calledIt: "Send a 🚨, then land it."
        case .overflow: "Fill the loo: that's 25 in."
        case .regulars: "Get a 🔥 7 with a pal."
        case .fullMenu: "Have every kind on the wheel."
        case .poet: "Send one in your own words."
        case .poocasso: "Draw something while you go."
        }
    }
}

extension GutLogEntry {
    /// What this one earned you.
    public var earned: [Badge] { Badge.allCases.filter { badges?.contains($0.rawValue) == true } }
}

extension GutLog {
    public var badges: Set<Badge> { Set(entries.flatMap(\.earned)) }

    /// Pins a badge you don't have yet to the poo that earned it. False when you have it. Not an edit.
    public mutating func earn(_ badge: Badge, on id: UUID) -> Bool {
        guard !badges.contains(badge), let index = entries.firstIndex(where: { $0.id == id }) else { return false }
        entries[index].badges = (entries[index].badges ?? []).union([badge.rawValue])
        return true
    }

    /// Every kind on the wheel. A 🚨 that landed is logged as what it became, and still counts.
    public var hasHadEveryKind: Bool {
        Set(entries.map(\.type)).union(badges.contains(.calledIt) ? [.warning] : []).count == PooType.allCases.count
    }
}
