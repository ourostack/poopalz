import Foundation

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

    /// Every kind on the wheel.
    public var hasHadEveryKind: Bool {
        Set(entries.map(\.type)).isSuperset(of: PooType.onTheWheel)
    }
}
