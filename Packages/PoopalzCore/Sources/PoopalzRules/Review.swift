#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
#if canImport(Android)
import Android
#elseif canImport(Glibc)
import Glibc
#elseif canImport(WASILibc)
import WASILibc
#endif

/// Your year, or your month, in a few silly numbers, and what its cards say. Each app counts them from the log on the device.
public struct Review: Equatable, Sendable {
    public struct Spot: Equatable, Sendable, Identifiable {
        public var latitude, longitude: Double
        public var count: Int
        public var id: String { "\(latitude),\(longitude)" }

        public init(latitude: Double, longitude: Double, count: Int) {
            (self.latitude, self.longitude, self.count) = (latitude, longitude, count)
        }

        public func kilometres(to other: Spot) -> Double {
            let (here, there) = (latitude * .pi / 180, other.latitude * .pi / 180)
            let (up, along) = (sin((there - here) / 2), sin((other.longitude - longitude) * .pi / 360))
            return 12_742 * asin(min(1, (up * up + cos(here) * cos(there) * along * along).squareRoot()))
        }
    }

    /// One to swipe to, and to share.
    public struct Card: Equatable, Sendable {
        public var emoji, title, words: String
    }

    /// "2026", or "January".
    public let name: String
    public let count: Int
    public let favourite: PooType
    public let favouriteCount: Int
    /// The hour you go most, 0 to 23.
    public let hour: Int
    /// The most days running.
    public let run: Int
    /// Most used first. Only from people who turned it on. Home and work in one city are one place: two poos that close
    /// sit on top of each other on the map.
    public let spots: [Spot]

    public init(name: String, count: Int, favourite: PooType, favouriteCount: Int, hour: Int, run: Int, spots: [Spot]) {
        (self.name, self.count, self.favourite, self.favouriteCount) = (name, count, favourite, favouriteCount)
        (self.hour, self.run, self.spots) = (hour, run, spots)
    }

    /// Nina's scales: every poo weighs a penny, which is 2.5 grams.
    public var grams: Double { Double(count) * 2.5 }

    /// `much` is the grams, written the way the person's device writes them.
    public func weight(_ much: String) -> String {
        let like = switch grams {
        case ..<40: "a slice of bread"
        case ..<90: "an egg"
        case ..<200: "a banana"
        case ..<500: "a grapefruit"
        case ..<800: "a football"
        default: "a pineapple"
        }
        return "If each weighs as much as a penny, that's \(much). About \(like)."
    }

    /// The ones anybody may see. Where you went is never one of them. `time` is the hour, written as the device writes it.
    public func cards(time: String, weight: String) -> [Card] {
        [
            Card(emoji: "💩", title: "\(count) poos", words: weight),
            Card(emoji: favourite.emoji, title: favourite.name, words: "Your kind of poo. \(favouriteCount) of them."),
            Card(emoji: "⏰", title: time, words: "The hour you're most likely to be on the loo."),
            Card(emoji: "🔥", title: run == 1 ? "Free spirit" : "\(run) days running", words: run == 1 ? "Never two days running. Unpredictable." : "Your longest run."),
        ]
    }

    /// What's under the map.
    public var places: String { spots.count == 1 ? "All in one place" : "\(spots.count) places" }
}
