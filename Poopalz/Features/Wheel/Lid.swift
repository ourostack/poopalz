import Foundation

/// What the app remembers about the Duo's lid: whether it has ever been opened, and when it last shut.
struct Lid: Equatable {
    /// True once the phone has been opened with Poopalz on screen. Until then the cover says there is more inside.
    var opened = false
    /// When the phone was last folded shut with Poopalz on screen.
    var shutAt: Date?

    mutating func moved(from old: Stage, to new: Stage, at time: Date) {
        if new.isOpen { opened = true }
        if old.isOpen, new == .cover { shutAt = time }
    }

    /// A drop this long before the lid shut still counts as just dropped.
    static let justDropped: TimeInterval = 120

    /// You dropped one with the phone open and have just folded it shut.
    func isDown(lastDrop: Date?, now: Date) -> Bool {
        guard let shutAt, let lastDrop else { return false }
        return now.timeIntervalSince(shutAt) < 6 && (0...Self.justDropped).contains(shutAt.timeIntervalSince(lastDrop))
    }
}

extension Stage {
    /// Open on the inner screen, wide or tall.
    var isOpen: Bool {
        switch self {
        case .book, .tall: true
        case .phone, .cover: false
        }
    }
}
