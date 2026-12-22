import Foundation
import PoopalzCore

/// What the iPhone Duo's cover screen says under the wheel. Pure, so `CoverNoteTests` checks it without a simulator.
enum CoverNote: Equatable {
    /// The feed hasn't answered yet and there is nothing saved to show.
    case loading
    /// Nobody has dropped anything.
    case quiet
    /// The newest drop in the feed, in the feed row's own words.
    case drop(FeedItem)
    /// You dropped one with the phone open and have just folded it shut.
    case lidDown

    /// A drop this long before the lid shut still counts as "just dropped".
    static let lidDownWindow: TimeInterval = 120
    /// How long "Lid down" stays before the newest drop takes its place.
    static let lidDownStay: TimeInterval = 6

    static func resolve(newest: FeedItem?, loaded: Bool, lastDrop: Date?, shut: Date?, now: Date) -> CoverNote {
        if let shut, let lastDrop, now.timeIntervalSince(shut) < lidDownStay, (0...lidDownWindow).contains(shut.timeIntervalSince(lastDrop)) {
            return .lidDown
        }
        if let newest { return .drop(newest) }
        return loaded ? .quiet : .loading
    }
}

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
